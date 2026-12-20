/*
 * mqtt_client.c —— MQTT 通信模块实现
 * 连接流程（设计说明书 §6.4 重连状态机）：
 *   WIFI_CONNECTING -> MQTT_CONNECTING -> MQTT_OK
 *   MQTT_OK 中 Yield 或发布失败 -> RECONNECTING（2s/5s/10s退避）-> 重新连接
 * 重连固定动作：重新订阅cmd主题 -> 立即发布status(online=true,retained) -> 恢复data周期上报
 */
#include <stdio.h>
#include <string.h>
#include "cmsis_os2.h"
#include "los_task.h"
#include "config_network.h"
#include "MQTTClient.h"

#include "app_config.h"
#include "cs_device.h"
#include "protocol.h"
#include "command.h"
#include "mqtt_client.h"

/* ================== 通信参数 ================== */
#define CS_MQTT_KEEPALIVE_S         60
#define CS_MQTT_CMD_TIMEOUT_MS      2000
#define CS_MQTT_YIELD_MS            500
#define CS_MAX_BUFFER_LENGTH        1024
#define CS_QUEUE_DEPTH              16
#define CS_QUEUE_PAYLOAD_LEN        512
#define CS_CMD_HISTORY_SIZE         8
#define CS_BACKOFF_MAX_IDX          2

/* ================== 主题规划（接口文档 v1.2 §3） ================== */
#define TOPIC_DATA      "classroom/" CS_CLASSROOM_ID "/device/" CS_DEVICE_ID "/data"
#define TOPIC_STATUS    "classroom/" CS_CLASSROOM_ID "/device/" CS_DEVICE_ID "/status"
#define TOPIC_ALARM     "classroom/" CS_CLASSROOM_ID "/device/" CS_DEVICE_ID "/alarm"
#define TOPIC_CMD       "classroom/" CS_CLASSROOM_ID "/device/" CS_DEVICE_ID "/cmd"
#define TOPIC_CMD_RESP  "classroom/" CS_CLASSROOM_ID "/device/" CS_DEVICE_ID "/cmd_resp"

static const char *g_topics[PROTO_TOPIC_MAX] = {
    TOPIC_DATA,
    TOPIC_STATUS,
    TOPIC_ALARM,
    TOPIC_CMD_RESP,
};

static Network    s_network;
static MQTTClient s_client;
static unsigned char s_send_buf[CS_MAX_BUFFER_LENGTH];
static unsigned char s_read_buf[CS_MAX_BUFFER_LENGTH];

static volatile uint8_t s_connected = 0;

/* ================== 重连状态机 ================== */
typedef enum {
    CS_MQTT_STATE_WIFI_CONNECTING = 0,
    CS_MQTT_STATE_MQTT_CONNECTING,
    CS_MQTT_STATE_MQTT_OK,
    CS_MQTT_STATE_RECONNECTING,
} cs_mqtt_state_e;

/* ================== 待发布消息队列（仅 mqtt_thread 发布） ================== */
typedef struct {
    uint8_t  topic;
    uint8_t  qos;
    uint8_t  retain;
    uint16_t len;
    char     payload[CS_QUEUE_PAYLOAD_LEN];
} cs_msg_item_t;

static cs_msg_item_t s_queue[CS_QUEUE_DEPTH];
static uint8_t s_q_head = 0;
static uint8_t s_q_tail = 0;
static osMutexId_t s_queue_mutex = NULL;

static void queue_lock(void)
{
    if (s_queue_mutex != NULL) {
        (void)osMutexAcquire(s_queue_mutex, osWaitForever);
    }
}

static void queue_unlock(void)
{
    if (s_queue_mutex != NULL) {
        (void)osMutexRelease(s_queue_mutex);
    }
}

void mqtt_enqueue_msg(uint8_t topic, const char *payload, uint8_t qos, uint8_t retain)
{
    size_t payload_len;
    uint8_t next;
    cs_msg_item_t *item;

    /* 断网期间不缓存、不补传任何数据（接口文档§11 明确边界） */
    if (s_connected == 0 || payload == NULL || topic >= PROTO_TOPIC_MAX) {
        return;
    }

    payload_len = strlen(payload);
    if (payload_len >= CS_QUEUE_PAYLOAD_LEN) {
        printf("mqtt msg too long(%u), drop\n", (unsigned int)payload_len);
        return;
    }

    queue_lock();
    next = (uint8_t)((s_q_tail + 1) % CS_QUEUE_DEPTH);
    if (next == s_q_head) {
        printf("mqtt queue full, drop topic=%d\n", topic);
        queue_unlock();
        return;
    }
    item = &s_queue[s_q_tail];
    item->topic = topic;
    item->qos = qos;
    item->retain = retain;
    item->len = (uint16_t)payload_len;
    memcpy(item->payload, payload, payload_len + 1);
    s_q_tail = next;
    queue_unlock();
}

static void queue_clear(void)
{
    queue_lock();
    s_q_head = s_q_tail;
    queue_unlock();
}

static int mqtt_publish_msg(const cs_msg_item_t *item)
{
    MQTTMessage message;
    int rc;

    message.qos = item->qos;
    message.retained = item->retain;
    message.dup = 0;
    message.id = 0;
    message.payload = (void *)item->payload;
    message.payloadlen = item->len;

    rc = MQTTPublish(&s_client, (char *)g_topics[item->topic], &message);
    if (rc != 0) {
        printf("mqtt publish fail rc=%d topic=%s\n", rc, g_topics[item->topic]);
        return -1;
    }
    if (item->topic != PROTO_TOPIC_DATA) {
        printf("mqtt publish ok: %s\n", item->payload);
    }
    return 0;
}

static int queue_drain(void)
{
    cs_msg_item_t item;
    uint8_t have = 0;

    for (;;) {
        have = 0;
        queue_lock();
        if (s_q_head != s_q_tail) {
            item = s_queue[s_q_head];
            s_q_head = (uint8_t)((s_q_head + 1) % CS_QUEUE_DEPTH);
            have = 1;
        }
        queue_unlock();

        if (have == 0) {
            break;
        }
        if (mqtt_publish_msg(&item) != 0) {
            return -1;
        }
    }
    return 0;
}

/* ================== cmd 幂等历史（重复cmd_id直接重发上次回执） ================== */
typedef struct {
    char cmd_id[40];
    char resp[PROTO_MSG_BUF_SIZE];
} cs_cmd_history_item_t;

static cs_cmd_history_item_t s_cmd_history[CS_CMD_HISTORY_SIZE];
static uint8_t s_cmd_history_idx = 0;

static const char *cmd_history_find(const char *cmd_id)
{
    for (int i = 0; i < CS_CMD_HISTORY_SIZE; i++) {
        if (s_cmd_history[i].cmd_id[0] != 0 && strcmp(s_cmd_history[i].cmd_id, cmd_id) == 0) {
            return s_cmd_history[i].resp;
        }
    }
    return NULL;
}

static void cmd_history_add(const char *cmd_id, const char *resp)
{
    snprintf(s_cmd_history[s_cmd_history_idx].cmd_id, sizeof(s_cmd_history[0].cmd_id), "%s", cmd_id);
    snprintf(s_cmd_history[s_cmd_history_idx].resp, sizeof(s_cmd_history[0].resp), "%s", resp);
    s_cmd_history_idx = (uint8_t)((s_cmd_history_idx + 1) % CS_CMD_HISTORY_SIZE);
}

/* ================== status 变化检测（执行器/模式变化即报） ================== */
typedef struct {
    uint8_t door_lock;
    uint8_t buzzer;
    uint8_t alarm_light;
    uint8_t ventilation;
    uint8_t work_mode;
    uint8_t valid;
} cs_status_snapshot_t;

static cs_status_snapshot_t s_status_last = {0};

static void status_publish_if_changed(void)
{
    cs_status_snapshot_t cur = {0};
    char buf[PROTO_MSG_BUF_SIZE];

    cs_lock();
    cur.door_lock = g_cs.door_lock;
    cur.buzzer = g_cs.buzzer;
    cur.alarm_light = g_cs.alarm_light;
    cur.ventilation = g_cs.ventilation;
    cur.work_mode = (uint8_t)g_cs.work_mode;
    cs_unlock();
    cur.valid = 1;

    if (s_status_last.valid && memcmp(&cur, &s_status_last, sizeof(cur)) == 0) {
        return;
    }

    if (proto_build_status(buf, sizeof(buf)) > 0) {
        mqtt_enqueue_msg(PROTO_TOPIC_STATUS, buf, 1, 1);    /* QoS1 + retain */
        s_status_last = cur;
    }
}

/* ================== cmd 消息回调（在 MQTTYield 中执行） ================== */
static void on_message_arrived(MessageData *data)
{
    proto_cmd_t cmd;
    char reason[24] = {0};
    char resp[PROTO_MSG_BUF_SIZE] = {0};
    const char *result_str;
    const char *last_resp;
    uint8_t result;

    printf("cmd arrived: %.*s\n", (int)data->message->payloadlen, (char *)data->message->payload);

    if (proto_parse_cmd((const char *)data->message->payload, data->message->payloadlen, &cmd) != 0) {
        printf("parse cmd failed, drop\n");
        return;
    }

    /* 幂等：收到重复cmd_id时不重复执行，直接重发上次回执（接口文档§9） */
    last_resp = cmd_history_find(cmd.cmd_id);
    if (last_resp != NULL) {
        mqtt_enqueue_msg(PROTO_TOPIC_CMD_RESP, last_resp, 1, 0);
        printf("duplicate cmd_id %s, resend last resp\n", cmd.cmd_id);
        return;
    }

    result = cs_execute_command(cmd.command, cmd.para_value, cmd.has_para, reason, sizeof(reason));
    result_str = (result == CMD_RESULT_SUCCESS) ? "success" :
                 ((result == CMD_RESULT_FAIL) ? "fail" : "ignored");

    if (proto_build_cmd_resp(resp, sizeof(resp), cmd.cmd_id, result_str, reason) > 0) {
        cmd_history_add(cmd.cmd_id, resp);
        mqtt_enqueue_msg(PROTO_TOPIC_CMD_RESP, resp, 1, 0);     /* QoS1，1s内回执 */
        printf("cmd %s: %s %s\n", cmd.command, result_str, reason);
    }
}

/* ================== WiFi 连接（复用智慧农业例程实现） ================== */
static WifiLinkedInfo s_wifi_info;

static void wifi_connect(void)
{
    int gw, netmask;
    WifiLinkedInfo *info = &s_wifi_info;
    uint8_t mac_address[6] = CS_WIFI_MAC;
    unsigned int retry = 15;

    FlashInit();
    VendorSet(VENDOR_ID_WIFI_MODE, "STA", 3);                    /* 配置为Wifi STA模式 */
    VendorSet(VENDOR_ID_MAC, mac_address, 6);                    /* 每块板卡MAC必须唯一 */
    VendorSet(VENDOR_ID_WIFI_ROUTE_SSID, CS_ROUTE_SSID, sizeof(CS_ROUTE_SSID));
    VendorSet(VENDOR_ID_WIFI_ROUTE_PASSWD, CS_ROUTE_PASSWORD, sizeof(CS_ROUTE_PASSWORD));
    SetWifiModeOff();
    SetWifiModeOn();

    while (retry) {
        if (GetLinkedInfo(info) == WIFI_SUCCESS) {
            if (info->connState == WIFI_CONNECTED && info->ipAddress != 0) {
                printf("wifi IP (%s)\n", inet_ntoa(info->ipAddress));
                if (WIFI_SUCCESS == GetLocalWifiGw(&gw)) {
                    printf("wifi GW (%s)\n", inet_ntoa(gw));
                }
                if (WIFI_SUCCESS == GetLocalWifiNetmask(&netmask)) {
                    printf("wifi NETMASK (%s)\n", inet_ntoa(netmask));
                }
                (void)SetLocalWifiGw();
                break;
            }
        }
        LOS_Msleep(1000);
        retry--;
    }
    if (retry == 0) {
        printf("wifi connect timeout\n");
    }
}

/* ================== MQTT 连接与订阅 ================== */
static int mqtt_do_connect(void)
{
    int rc;
    char lwt_buf[192] = {0};
    MQTTString client_id = MQTTString_initializer;
    MQTTString user_name = MQTTString_initializer;
    MQTTString password = MQTTString_initializer;
    MQTTString will_topic = MQTTString_initializer;
    MQTTString will_message = MQTTString_initializer;
    MQTTPacket_connectData conn = MQTTPacket_connectData_initializer;

    NetworkInit(&s_network);
    rc = NetworkConnect(&s_network, CS_BROKER_ADDR, CS_BROKER_PORT);
    if (rc != 0) {
        printf("network connect fail %d\n", rc);
        /* 不在此返回：后续MQTTConnect会失败，由统一失败分支清理socket */
    }

    MQTTClientInit(&s_client, &s_network, CS_MQTT_CMD_TIMEOUT_MS,
                   s_send_buf, sizeof(s_send_buf), s_read_buf, sizeof(s_read_buf));

    if (proto_build_lwt(lwt_buf, sizeof(lwt_buf)) <= 0) {
        printf("build lwt failed\n");
    }

    /* ClientID 规则：设备端 dev-{设备编号}（接口文档§2），全局唯一防互踢 */
    client_id.cstring = CS_DEVICE_ID;
    user_name.cstring = CS_MQTT_USERNAME;
    password.cstring = CS_MQTT_PASSWORD;
    will_topic.cstring = (char *)TOPIC_STATUS;
    will_message.cstring = lwt_buf;

    conn.clientID = client_id;
    conn.username = user_name;
    conn.password = password;
    conn.willFlag = 1;
    conn.will.topicName = will_topic;
    conn.will.message = will_message;
    conn.will.qos = 1;
    conn.will.retained = 1;
    conn.MQTTVersion = 4;
    conn.keepAliveInterval = CS_MQTT_KEEPALIVE_S;
    conn.cleansession = 1;

    rc = MQTTConnect(&s_client, &conn);
    if (rc != 0) {
        printf("MQTTConnect fail %d\n", rc);
        MQTTDisconnect(&s_client);
        NetworkDisconnect(&s_network);
        return -1;
    }

    rc = MQTTSubscribe(&s_client, TOPIC_CMD, 1, on_message_arrived);
    if (rc != 0) {
        printf("MQTTSubscribe fail %d\n", rc);
        MQTTDisconnect(&s_client);
        NetworkDisconnect(&s_network);
        return -1;
    }

    printf("mqtt connected: %s:%d, clientid=%s\n", CS_BROKER_ADDR, CS_BROKER_PORT, CS_DEVICE_ID);
    return 0;
}

/* ================== MQTT 线程主循环 ================== */
void mqtt_thread_entry(void *args)
{
    cs_mqtt_state_e state = CS_MQTT_STATE_WIFI_CONNECTING;
    uint8_t backoff = 0;
    static const uint32_t backoff_ms[CS_BACKOFF_MAX_IDX + 1] = {2000, 5000, 10000};

    (void)args;
    s_queue_mutex = osMutexNew(NULL);

    while (1) {
        switch (state) {
        case CS_MQTT_STATE_WIFI_CONNECTING:
            wifi_connect();
            state = CS_MQTT_STATE_MQTT_CONNECTING;
            break;

        case CS_MQTT_STATE_MQTT_CONNECTING:
            if (mqtt_do_connect() == 0) {
                cs_lock();
                g_cs.online = 1;
                cs_unlock();
                s_connected = 1;
                s_status_last.valid = 0;                    /* 连接建立后立即发布status */
                status_publish_if_changed();
                backoff = 0;
                state = CS_MQTT_STATE_MQTT_OK;
            } else {
                state = CS_MQTT_STATE_RECONNECTING;
            }
            break;

        case CS_MQTT_STATE_MQTT_OK:
            if (MQTTYield(&s_client, CS_MQTT_YIELD_MS) != 0) {
                printf("mqtt yield fail, reconnect\n");
                state = CS_MQTT_STATE_RECONNECTING;
                break;
            }
            if (queue_drain() != 0) {
                state = CS_MQTT_STATE_RECONNECTING;
                break;
            }
            status_publish_if_changed();                    /* 执行器/模式变化即报 */
            osDelay(1);
            break;

        case CS_MQTT_STATE_RECONNECTING:
            if (s_connected) {
                s_connected = 0;
                cs_lock();
                g_cs.online = 0;
                cs_unlock();
                MQTTDisconnect(&s_client);
                NetworkDisconnect(&s_network);
            }
            queue_clear();                                  /* 断网期间不缓存、不补传 */
            printf("mqtt reconnect after %ums\n", (unsigned int)backoff_ms[backoff]);
            LOS_Msleep(backoff_ms[backoff]);
            if (backoff < CS_BACKOFF_MAX_IDX) {
                backoff++;
            }
            state = CS_MQTT_STATE_WIFI_CONNECTING;
            break;

        default:
            state = CS_MQTT_STATE_WIFI_CONNECTING;
            break;
        }
    }
}

uint32_t mqtt_is_connected(void)
{
    return s_connected;
}

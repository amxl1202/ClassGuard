/*
 * protocol.c —— 消息协议层实现（MQTT接口文档 v1.2）
 * 所有 proto_build_* 函数内部自行加锁读取 g_cs，调用方不得持锁调用。
 */
#include <stdio.h>
#include <string.h>
#include "cJSON.h"
#include "protocol.h"
#include "cs_device.h"
#include "app_config.h"

static const char *g_alarm_type_str[ALARM_TYPE_MAX] = {
    "smoke",        /* ALARM_TYPE_SMOKE */
    "intrusion",    /* ALARM_TYPE_INTRUSION */
    "break_in",     /* ALARM_TYPE_BREAK_IN */
};

const char *proto_alarm_type_str(uint8_t type)
{
    if (type >= ALARM_TYPE_MAX) {
        return "unknown";
    }
    return g_alarm_type_str[type];
}

/* 公共信封：v / classroom_id / device_id / seq / msg_type（接口文档§4） */
static void proto_add_common(cJSON *root, const char *msg_type, uint32_t seq)
{
    cJSON_AddNumberToObject(root, "v", 1);
    cJSON_AddStringToObject(root, "classroom_id", CS_CLASSROOM_ID);
    cJSON_AddStringToObject(root, "device_id", CS_DEVICE_ID);
    cJSON_AddNumberToObject(root, "seq", seq);
    cJSON_AddStringToObject(root, "msg_type", msg_type);
}

/* 执行器状态对象（status.actuators 与 cmd_resp.state 结构一致） */
static void proto_add_state_obj(cJSON *root, const char *key,
                                uint8_t door_lock, uint8_t buzzer,
                                uint8_t alarm_light, uint8_t ventilation)
{
    cJSON *state = cJSON_CreateObject();

    if (state == NULL) {
        return;
    }
    cJSON_AddStringToObject(state, "door_lock", door_lock == DOOR_LOCKED ? "locked" : "unlocked");
    cJSON_AddStringToObject(state, "buzzer", buzzer == ON ? "on" : "off");
    cJSON_AddStringToObject(state, "alarm_light", alarm_light == ON ? "on" : "off");
    cJSON_AddStringToObject(state, "ventilation", ventilation == ON ? "on" : "off");
    cJSON_AddItemToObject(root, key, state);
}

static int proto_finish(cJSON *root, char *buf, size_t size)
{
    int len = -1;
    char *str = cJSON_PrintUnformatted(root);

    if (str != NULL) {
        size_t str_len = strlen(str);
        if (str_len + 1 <= size) {
            memcpy(buf, str, str_len + 1);
            len = (int)str_len;
        }
        cJSON_free(str);
    }
    cJSON_Delete(root);
    return len;
}

/* ================== data —— 传感器数据上报 ================== */
int proto_build_data(char *buf, size_t size)
{
    float smoke;
    uint8_t pir, door, mode;
    uint32_t seq;
    cJSON *root;

    cs_lock();
    seq = g_cs.seq++;
    smoke = g_cs.smoke;
    pir = g_cs.pir_person;
    door = g_cs.door_open;
    mode = (uint8_t)g_cs.work_mode;
    cs_unlock();

    root = cJSON_CreateObject();
    if (root == NULL) {
        return -1;
    }

    proto_add_common(root, "data", seq);
    cJSON_AddNumberToObject(root, "smoke", smoke);
    cJSON_AddStringToObject(root, "pir", pir ? "person" : "none");
    cJSON_AddStringToObject(root, "door", door ? "open" : "closed");
    cJSON_AddStringToObject(root, "work_mode", mode == WORK_MODE_ARMED ? "armed" : "disarmed");

    return proto_finish(root, buf, size);
}

/* ================== status —— 设备状态上报 ================== */
int proto_build_status(char *buf, size_t size)
{
    uint8_t door_lock, buzzer, alarm_light, ventilation, mode;
    uint32_t seq;
    cJSON *root;

    cs_lock();
    seq = g_cs.seq++;
    door_lock = g_cs.door_lock;
    buzzer = g_cs.buzzer;
    alarm_light = g_cs.alarm_light;
    ventilation = g_cs.ventilation;
    mode = (uint8_t)g_cs.work_mode;
    cs_unlock();

    root = cJSON_CreateObject();
    if (root == NULL) {
        return -1;
    }

    proto_add_common(root, "status", seq);
    cJSON_AddBoolToObject(root, "online", 1);
    cJSON_AddStringToObject(root, "work_mode", mode == WORK_MODE_ARMED ? "armed" : "disarmed");
    proto_add_state_obj(root, "actuators", door_lock, buzzer, alarm_light, ventilation);

    return proto_finish(root, buf, size);
}

/* ================== LWT —— 遗嘱消息（broker代发，无seq） ================== */
int proto_build_lwt(char *buf, size_t size)
{
    cJSON *root = cJSON_CreateObject();

    if (root == NULL) {
        return -1;
    }

    cJSON_AddNumberToObject(root, "v", 1);
    cJSON_AddStringToObject(root, "classroom_id", CS_CLASSROOM_ID);
    cJSON_AddStringToObject(root, "device_id", CS_DEVICE_ID);
    cJSON_AddStringToObject(root, "msg_type", "status");
    cJSON_AddBoolToObject(root, "online", 0);

    return proto_finish(root, buf, size);
}

/* ================== alarm —— 告警事件 ================== */
int proto_build_alarm(char *buf, size_t size, uint8_t type, const char *detail, const char *action_taken)
{
    char alarm_id[40] = {0};
    uint32_t seq;
    cJSON *root, *actions;

    proto_gen_alarm_id(alarm_id, sizeof(alarm_id));

    cs_lock();
    seq = g_cs.seq++;
    cs_unlock();

    root = cJSON_CreateObject();
    if (root == NULL) {
        return -1;
    }

    proto_add_common(root, "alarm", seq);
    cJSON_AddStringToObject(root, "alarm_id", alarm_id);
    cJSON_AddStringToObject(root, "type", proto_alarm_type_str(type));
    cJSON_AddStringToObject(root, "level", "critical");     /* 本期全部告警默认critical */
    cJSON_AddStringToObject(root, "detail", detail != NULL ? detail : "");

    actions = (action_taken != NULL) ? cJSON_Parse(action_taken) : NULL;
    if (actions == NULL) {
        actions = cJSON_CreateArray();
    }
    cJSON_AddItemToObject(root, "action_taken", actions);

    return proto_finish(root, buf, size);
}

/* ================== cmd_resp —— 指令执行回执 ================== */
int proto_build_cmd_resp(char *buf, size_t size, const char *cmd_id, const char *result, const char *reason)
{
    uint8_t door_lock, buzzer, alarm_light, ventilation;
    uint32_t seq;
    cJSON *root;

    cs_lock();
    seq = g_cs.seq++;
    door_lock = g_cs.door_lock;
    buzzer = g_cs.buzzer;
    alarm_light = g_cs.alarm_light;
    ventilation = g_cs.ventilation;
    cs_unlock();

    root = cJSON_CreateObject();
    if (root == NULL) {
        return -1;
    }

    proto_add_common(root, "cmd_resp", seq);
    cJSON_AddStringToObject(root, "cmd_id", cmd_id != NULL ? cmd_id : "");
    cJSON_AddStringToObject(root, "result", result != NULL ? result : "fail");
    cJSON_AddStringToObject(root, "reason", reason != NULL ? reason : "");
    proto_add_state_obj(root, "state", door_lock, buzzer, alarm_light, ventilation);

    return proto_finish(root, buf, size);
}

/* ================== cmd —— 控制指令解析 ================== */
int proto_parse_cmd(const char *payload, size_t len, proto_cmd_t *out)
{
    cJSON *root, *item;
    char *str;

    if (payload == NULL || out == NULL) {
        return -1;
    }
    memset(out, 0, sizeof(*out));

    root = cJSON_ParseWithLength(payload, len);
    if (root == NULL) {
        return -1;
    }

    /* 校验 msg_type == cmd */
    item = cJSON_GetObjectItem(root, "msg_type");
    str = cJSON_GetStringValue(item);
    if (str == NULL || strcmp(str, "cmd") != 0) {
        cJSON_Delete(root);
        return -1;
    }

    item = cJSON_GetObjectItem(root, "cmd_id");
    str = cJSON_GetStringValue(item);
    if (str == NULL) {
        cJSON_Delete(root);
        return -1;
    }
    snprintf(out->cmd_id, sizeof(out->cmd_id), "%s", str);

    item = cJSON_GetObjectItem(root, "command");
    str = cJSON_GetStringValue(item);
    if (str == NULL) {
        cJSON_Delete(root);
        return -1;
    }
    snprintf(out->command, sizeof(out->command), "%s", str);

    item = cJSON_GetObjectItem(root, "paras");
    if (item != NULL) {
        cJSON *value = cJSON_GetObjectItem(item, "value");
        str = cJSON_GetStringValue(value);
        if (str != NULL) {
            snprintf(out->para_value, sizeof(out->para_value), "%s", str);
            out->has_para = 1;
        }
    }

    cJSON_Delete(root);
    return 0;
}

/* ================== alarm_id 生成 ================== */
void proto_gen_alarm_id(char *buf, size_t size)
{
    uint32_t n;

    cs_lock();
    n = ++g_cs.alarm_seq;
    cs_unlock();

    /* 设备端无RTC（接口文档§4），日期段以教室编号替代，序号保证设备内唯一 */
    snprintf(buf, size, "alarm-%010u", (unsigned int)n);
}

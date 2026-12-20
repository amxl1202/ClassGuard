/*
 * main.c —— 智能教室安防系统 设备端入口（线程编排与生命周期管理）
 * 依据：《系统设计说明书（第8组）》V1.5 第六章、《MQTT接口文档》v1.2。
 * 线程模型（§6.2）：
 *   mqtt_thread   —— MQTT收发、Yield、断线重连、cmd解析与回执发布（事件驱动）
 *   sensor_thread —— 轮询烟雾/红外/门磁、更新共享数据、驱动告警引擎、data周期上报（2s）
 *   alarm_thread  —— 告警联动执行（蜂鸣器、告警灯、通风）（500ms）
 *   lcd_thread    —— LCD显示刷新（500ms）
 * 线程间以互斥锁保护共享设备状态结构体。
 */
#include <stdio.h>
#include <string.h>
#include "cmsis_os2.h"
#include "los_task.h"
#include "lz_hardware.h"
#include "ohos_init.h"

#include "app_config.h"
#include "cs_device.h"
#include "bsp.h"
#include "protocol.h"
#include "mqtt_client.h"
#include "alarm_engine.h"
#include "display.h"

#define LOG_CS_TAG                 "cs"
#define LOG_CS_TAG_INFO            "[" LOG_CS_TAG "          %4d] "

#define THREAD_START_INFO                                      \
{                                                              \
    int len = strlen(__FUNCTION__);                            \
    int count = (44 - len)/2;                                  \
    char temp[51] = {0};                                       \
    memset(temp, '=', count);                                  \
    memcpy(&temp[count], __FUNCTION__, len);                   \
    temp[strlen(temp)] = ' ';                                  \
    memcpy(&temp[strlen(temp)], "start", 5);                   \
    if(len%2)temp[strlen(temp)] = ' ';                         \
    memset(&temp[strlen(temp)], '=', count);                   \
    printf(LOG_CS_TAG_INFO"%s\r\n", __LINE__, temp);           \
}

#define CS_THREAD_MAX              4

/* ================== 设备共享状态（跨线程访问需持锁） ================== */
cs_device_t g_cs = {
    .smoke = 0.0f,
    .pir_person = 0,
    .door_open = 0,
    .door_lock = DOOR_UNLOCKED,
    .buzzer = OFF,
    .alarm_light = OFF,
    .ventilation = OFF,
    .work_mode = WORK_MODE_DISARMED,    /* 默认撤防，可通过set_mode切换 */
    .want_buzzer = OFF,
    .want_alarm_light = OFF,
    .want_ventilation = OFF,
    .smoke_over_cnt = 0,
    .alarm_cd = {0},
    .seq = 0,
    .alarm_seq = 0,
    .online = 0,
};

static osMutexId_t s_cs_mutex = NULL;
static uint32_t s_thread_id[CS_THREAD_MAX] = {0};

void cs_lock(void)
{
    if (s_cs_mutex != NULL) {
        (void)osMutexAcquire(s_cs_mutex, osWaitForever);
    }
}

void cs_unlock(void)
{
    if (s_cs_mutex != NULL) {
        (void)osMutexRelease(s_cs_mutex);
    }
}

/* ================== sensor_thread：采集 + 告警判定 + data上报 ================== */
static void sensor_thread_entry(void *args)
{
    char buf[PROTO_MSG_BUF_SIZE];
    float smoke;
    uint8_t pir, door;

    (void)args;
    THREAD_START_INFO

    bsp_sensor_init();
    printf(LOG_CS_TAG_INFO"传感器初始化完成\r\n", __LINE__);

    while (1) {
        smoke = bsp_get_smoke();
        pir = bsp_get_pir();
        door = bsp_get_door();

        cs_lock();
        g_cs.smoke = smoke;
        g_cs.pir_person = pir;
        g_cs.door_open = door;
        cs_unlock();

        printf(LOG_CS_TAG_INFO"烟雾:%.1f%% 红外:%s 门磁:%s\r\n", __LINE__,
               smoke, pir ? "有人" : "无人", door ? "开启" : "闭合");

        ae_tick();      /* R1~R4判定（含烟雾去抖与同类告警冷却） */

        if (proto_build_data(buf, sizeof(buf)) > 0) {
            mqtt_enqueue_msg(PROTO_TOPIC_DATA, buf, 0, 0);      /* QoS0，2s周期 */
        }

        LOS_Msleep(CS_DATA_PERIOD_MS);
    }
}

/* ================== alarm_thread：告警联动执行 ================== */
static void alarm_thread_entry(void *args)
{
    (void)args;
    THREAD_START_INFO

    bsp_actuator_init();
    printf(LOG_CS_TAG_INFO"执行器初始化完成\r\n", __LINE__);

    while (1) {
        ae_apply_linkage();
        LOS_Msleep(500);
    }
}

/* ================== lcd_thread：LCD显示刷新 ================== */
static void lcd_thread_entry(void *args)
{
    (void)args;
    THREAD_START_INFO

    display_init();
    printf(LOG_CS_TAG_INFO"LCD初始化完成\r\n", __LINE__);

    while (1) {
        display_refresh();
        LOS_Msleep(500);
    }
}

/* ================== 任务创建（沿用智慧农业例程，static避免全局符号冲突） ================== */
static int create_task(unsigned int *threadID, uint32_t size, uint8_t prio, ThreadFunc func, void *args, const char *owner)
{
    int ret = 0;
    TSK_INIT_PARAM_S task = {0};

    task.pfnTaskEntry = (TSK_ENTRY_FUNC)func;
    task.uwStackSize  = size;
    task.pcName       = (char *)owner;
    task.uwArg        = (uint32_t)args;
    task.usTaskPrio   = prio > 30 ? 30 : prio;
    ret = LOS_TaskCreate(threadID, &task);
    if (ret != LOS_OK) {
        LZ_HARDWARE_LOGE("create_task", "%s ret = 0x%x\n", ret == LOS_OK ? "OK" : "FAILURE", ret);
    }

    return (ret == LOS_OK) ? LZ_HARDWARE_SUCCESS : LZ_HARDWARE_FAILURE;
}

/* ================== 例程入口（APP_FEATURE_INIT 注册，同智慧农业例程） ================== */
void cs_main(void)
{
    LOS_Msleep(1000);
    printf(LOG_CS_TAG_INFO"欢迎使用 智能教室安防 教室:%s 设备:%s\r\n",
           __LINE__, CS_CLASSROOM_ID, CS_DEVICE_ID);

    s_cs_mutex = osMutexNew(NULL);
    if (s_cs_mutex == NULL) {
        printf(LOG_CS_TAG_INFO"互斥锁创建失败\r\n", __LINE__);
    }

    create_task(&s_thread_id[0], 10240, 15, lcd_thread_entry, &g_cs, "lcd");
    LOS_Msleep(10);
    create_task(&s_thread_id[1], 10240, 15, sensor_thread_entry, &g_cs, "sensor");
    LOS_Msleep(10);
    create_task(&s_thread_id[2], 10240, 15, alarm_thread_entry, &g_cs, "alarm");
    LOS_Msleep(10);
    create_task(&s_thread_id[3], 10240, 15, mqtt_thread_entry, &g_cs, "mqtt");
}

APP_FEATURE_INIT(cs_main);

/*
 * cs_device.h —— 智能教室安防系统 设备端公共类型与共享状态
 * 共享状态跨线程访问必须持有 cs_lock()/cs_unlock()。
 */
#ifndef __CS_DEVICE_H__
#define __CS_DEVICE_H__

#include <stdint.h>

/* ================== 枚举定义 ================== */

/* 工作模式：只影响本地自动告警判定（R1~R4），不影响任何远程指令执行 */
typedef enum {
    WORK_MODE_ARMED    = 0,     /* 布防 */
    WORK_MODE_DISARMED = 1,     /* 撤防 */
} work_mode_e;

typedef enum {
    OFF = 0,
    ON  = 1,
} switch_status_e;

typedef enum {
    DOOR_UNLOCKED = 0,          /* 门禁开锁 */
    DOOR_LOCKED   = 1,          /* 门禁上锁 */
} door_lock_state_e;

/* 指令执行结果（cmd_resp.result，MQTT接口文档 v1.2 §9） */
typedef enum {
    CMD_RESULT_SUCCESS = 0,
    CMD_RESULT_FAIL    = 1,
    CMD_RESULT_IGNORED = 2,
} cmd_result_e;

/* 告警类型（MQTT接口文档 v1.2 §7） */
typedef enum {
    ALARM_TYPE_SMOKE = 0,       /* 烟雾告警 */
    ALARM_TYPE_INTRUSION,       /* 入侵告警 */
    ALARM_TYPE_BREAK_IN,        /* 闯入告警 */
    ALARM_TYPE_MAX,
} alarm_type_e;

/* ================== 设备共享状态 ================== */

typedef struct {
    /* 传感器数据 */
    float        smoke;                     /* 烟雾浓度相对值 % */
    uint8_t      pir_person;                /* 1=有人 0=无人 */
    uint8_t      door_open;                 /* 1=开启 0=闭合 */

    /* 执行器实际状态（status/cmd_resp 上报依据） */
    uint8_t      door_lock;                 /* door_lock_state_e */
    uint8_t      buzzer;                    /* switch_status_e */
    uint8_t      alarm_light;               /* switch_status_e */
    uint8_t      ventilation;               /* switch_status_e */

    /* 工作模式 */
    work_mode_e  work_mode;

    /* 告警引擎内部状态 */
    uint8_t      want_buzzer;               /* 告警联动期望状态（alarm_thread 同步到硬件） */
    uint8_t      want_alarm_light;
    uint8_t      want_ventilation;
    uint8_t      smoke_over_cnt;            /* 烟雾连续超阈值计数（采样周期） */
    uint8_t      alarm_cd[ALARM_TYPE_MAX];  /* 同类告警冷却倒计时（传感器tick） */

    /* 运行时 */
    uint32_t     seq;                       /* 消息自增序号，每次开机从0计数 */
    uint32_t     alarm_seq;                 /* alarm_id 自增序号 */
    uint8_t      online;                    /* MQTT 在线状态 1=在线 */
} cs_device_t;

/* 全部设备共享状态（定义于 main.c） */
extern cs_device_t g_cs;

/* 全局互斥锁（main.c 中创建，任何线程访问 g_cs 前必须加锁） */
void cs_lock(void);
void cs_unlock(void);

#endif /* __CS_DEVICE_H__ */

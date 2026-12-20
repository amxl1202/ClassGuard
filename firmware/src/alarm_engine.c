/*
 * alarm_engine.c —— 告警引擎实现（《MQTT接口文档》v1.2 §7）
 * R1：烟雾浓度超阈值（任意模式），连续3个采样周期去抖 -> 蜂鸣器+告警灯+自动通风，上报smoke告警
 * R2：布防状态下pir=person -> 上报intrusion告警（本地声光联动）
 * R3：布防状态下door=open -> 上报break_in告警（本地声光联动）
 * R4：撤防状态下pir/door变化 -> 仅随data上报，不产生告警
 * 节流：同一type的告警60s冷却期内不重复；冷却后条件仍满足则产生新alarm_id再次上报
 */
#include <stdio.h>
#include <string.h>
#include "lz_hardware.h"
#include "alarm_engine.h"
#include "cs_device.h"
#include "protocol.h"
#include "mqtt_client.h"
#include "bsp.h"
#include "app_config.h"

/* 告警联动：设置期望状态 + 生成并上报alarm消息 */
static void alarm_trigger(uint8_t type, const char *detail)
{
    const char *actions;
    char buf[PROTO_MSG_BUF_SIZE];

    cs_lock();
    g_cs.want_buzzer = ON;
    g_cs.want_alarm_light = ON;
    if (type == ALARM_TYPE_SMOKE) {
        g_cs.want_ventilation = ON;     /* 烟雾告警自动开启通风（R1） */
    }
    g_cs.alarm_cd[type] = CS_ALARM_COOLDOWN_TICKS;
    cs_unlock();

    switch (type) {
    case ALARM_TYPE_SMOKE:
        actions = "[\"buzzer_on\",\"alarm_light_on\",\"ventilation_on\"]";
        break;
    default:
        actions = "[\"buzzer_on\",\"alarm_light_on\"]";
        break;
    }

    if (proto_build_alarm(buf, sizeof(buf), type, detail, actions) > 0) {
        mqtt_enqueue_msg(PROTO_TOPIC_ALARM, buf, 1, 0);     /* QoS1 */
        printf("alarm: type=%s detail=%s\n", proto_alarm_type_str(type), detail);
    }
}

void ae_tick(void)
{
    uint8_t smoke_debounced, intr_cd, brk_cd, smoke_cd;
    float smoke;
    work_mode_e mode;
    uint8_t pir, door;

    cs_lock();

    /* 同类告警冷却倒计时（60s = 30 tick） */
    for (int i = 0; i < ALARM_TYPE_MAX; i++) {
        if (g_cs.alarm_cd[i] > 0) {
            g_cs.alarm_cd[i]--;
        }
    }

    /* 烟雾去抖计数：连续3个采样周期超阈值才判定 */
    if (g_cs.smoke > CS_SMOKE_THRESHOLD) {
        if (g_cs.smoke_over_cnt < 0xFF) {
            g_cs.smoke_over_cnt++;
        }
    } else {
        g_cs.smoke_over_cnt = 0;
    }

    smoke_debounced = (g_cs.smoke_over_cnt >= CS_SMOKE_DEBOUNCE_CNT) ? 1 : 0;
    smoke_cd = g_cs.alarm_cd[ALARM_TYPE_SMOKE];
    intr_cd = g_cs.alarm_cd[ALARM_TYPE_INTRUSION];
    brk_cd = g_cs.alarm_cd[ALARM_TYPE_BREAK_IN];
    smoke = g_cs.smoke;
    mode = g_cs.work_mode;
    pir = g_cs.pir_person;
    door = g_cs.door_open;

    cs_unlock();

    /* R1：烟雾告警（任意模式） */
    if (smoke_debounced && smoke_cd == 0) {
        char detail[96];
        snprintf(detail, sizeof(detail), "烟雾浓度 %.1f%% 超过阈值 %.0f%%",
                 smoke, CS_SMOKE_THRESHOLD);
        alarm_trigger(ALARM_TYPE_SMOKE, detail);
    }

    /* R2 / R3：仅布防状态下判定 */
    if (mode == WORK_MODE_ARMED) {
        if (pir && intr_cd == 0) {
            alarm_trigger(ALARM_TYPE_INTRUSION, "布防状态下检测到人员活动");
        }
        if (door && brk_cd == 0) {
            alarm_trigger(ALARM_TYPE_BREAK_IN, "布防状态下检测到门窗开启");
        }
    }
    /* R4：撤防状态下pir/door仅随data上报，此处不做任何动作 */
}

void ae_apply_linkage(void)
{
    uint8_t want_buzzer, want_alarm_light, want_ventilation;
    uint8_t cur_buzzer, cur_alarm_light, cur_ventilation;

    cs_lock();
    want_buzzer = g_cs.want_buzzer;
    want_alarm_light = g_cs.want_alarm_light;
    want_ventilation = g_cs.want_ventilation;
    cur_buzzer = g_cs.buzzer;
    cur_alarm_light = g_cs.alarm_light;
    cur_ventilation = g_cs.ventilation;
    cs_unlock();

    if (want_buzzer != cur_buzzer) {
        if (bsp_set_buzzer(want_buzzer) == LZ_HARDWARE_SUCCESS) {
            cs_lock();
            g_cs.buzzer = want_buzzer;
            cs_unlock();
        }
    }
    if (want_alarm_light != cur_alarm_light) {
        if (bsp_set_alarm_light(want_alarm_light) == LZ_HARDWARE_SUCCESS) {
            cs_lock();
            g_cs.alarm_light = want_alarm_light;
            cs_unlock();
        }
    }
    if (want_ventilation != cur_ventilation) {
        if (bsp_set_ventilation(want_ventilation) == LZ_HARDWARE_SUCCESS) {
            cs_lock();
            g_cs.ventilation = want_ventilation;
            cs_unlock();
        }
    }
}

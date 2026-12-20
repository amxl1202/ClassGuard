/*
 * command.c —— 远程指令执行实现
 * 指令表与错误码见《MQTT接口文档》v1.2 §8/§10。
 * 全部指令不受工作模式限制（工作模式只影响本地自动告警判定）。
 */
#include <stdio.h>
#include <string.h>
#include "lz_hardware.h"
#include "command.h"
#include "cs_device.h"
#include "bsp.h"
#include "mode_manager.h"

#define CMD_ERR_E01     "E01"   /* 不支持的命令 */
#define CMD_ERR_E02     "E02"   /* 参数非法 */
#define CMD_ERR_E03     "E03"   /* 执行失败（硬件操作异常） */
#define CMD_IGN_I01     "I01"   /* 忽略：当前无进行中的告警 */

static void set_reason(char *reason, size_t reason_size, const char *code)
{
    if (reason != NULL && reason_size > 0) {
        snprintf(reason, reason_size, "%s", code);
    }
}

uint8_t cs_execute_command(const char *command, const char *para_value, uint8_t has_para,
                           char *reason, size_t reason_size)
{
    if (command == NULL) {
        set_reason(reason, reason_size, CMD_ERR_E01);
        return CMD_RESULT_FAIL;
    }

    /* ---- 门禁上锁 / 开锁（安全类） ---- */
    if (strcmp(command, "door_lock") == 0 || strcmp(command, "door_unlock") == 0) {
        uint8_t locked = (strcmp(command, "door_lock") == 0) ? DOOR_LOCKED : DOOR_UNLOCKED;

        if (bsp_set_door_lock(locked) != LZ_HARDWARE_SUCCESS) {
            set_reason(reason, reason_size, CMD_ERR_E03);
            return CMD_RESULT_FAIL;
        }
        cs_lock();
        g_cs.door_lock = locked;
        cs_unlock();
        return CMD_RESULT_SUCCESS;
    }

    /* ---- 消音：蜂鸣器与告警灯关闭（安全类） ---- */
    if (strcmp(command, "alarm_silence") == 0) {
        uint8_t ongoing;

        cs_lock();
        ongoing = (g_cs.buzzer == ON || g_cs.alarm_light == ON) ? 1 : 0;
        cs_unlock();

        if (ongoing == 0) {
            set_reason(reason, reason_size, CMD_IGN_I01);
            return CMD_RESULT_IGNORED;
        }
        if (bsp_set_buzzer(OFF) != LZ_HARDWARE_SUCCESS ||
            bsp_set_alarm_light(OFF) != LZ_HARDWARE_SUCCESS) {
            set_reason(reason, reason_size, CMD_ERR_E03);
            return CMD_RESULT_FAIL;
        }
        cs_lock();
        g_cs.buzzer = OFF;
        g_cs.alarm_light = OFF;
        g_cs.want_buzzer = OFF;         /* 手动消音覆盖告警联动期望，冷却期内不再自动拉响 */
        g_cs.want_alarm_light = OFF;
        cs_unlock();
        return CMD_RESULT_SUCCESS;
    }

    /* ---- 告警灯 ---- */
    if (strcmp(command, "alarm_light_on") == 0 || strcmp(command, "alarm_light_off") == 0) {
        uint8_t on = (strcmp(command, "alarm_light_on") == 0) ? ON : OFF;

        if (bsp_set_alarm_light(on) != LZ_HARDWARE_SUCCESS) {
            set_reason(reason, reason_size, CMD_ERR_E03);
            return CMD_RESULT_FAIL;
        }
        cs_lock();
        g_cs.alarm_light = on;
        g_cs.want_alarm_light = on;
        cs_unlock();
        return CMD_RESULT_SUCCESS;
    }

    /* ---- 通风 ---- */
    if (strcmp(command, "ventilation_on") == 0 || strcmp(command, "ventilation_off") == 0) {
        uint8_t on = (strcmp(command, "ventilation_on") == 0) ? ON : OFF;

        if (bsp_set_ventilation(on) != LZ_HARDWARE_SUCCESS) {
            set_reason(reason, reason_size, CMD_ERR_E03);
            return CMD_RESULT_FAIL;
        }
        cs_lock();
        g_cs.ventilation = on;
        g_cs.want_ventilation = on;     /* 手动操作覆盖自动联动期望 */
        cs_unlock();
        return CMD_RESULT_SUCCESS;
    }

    /* ---- 布防 / 撤防切换 ---- */
    if (strcmp(command, "set_mode") == 0) {
        if (has_para == 0 || para_value == NULL) {
            set_reason(reason, reason_size, CMD_ERR_E02);
            return CMD_RESULT_FAIL;
        }
        if (strcmp(para_value, "armed") == 0) {
            mm_set_mode(WORK_MODE_ARMED);
        } else if (strcmp(para_value, "disarmed") == 0) {
            mm_set_mode(WORK_MODE_DISARMED);
        } else {
            set_reason(reason, reason_size, CMD_ERR_E02);
            return CMD_RESULT_FAIL;
        }
        return CMD_RESULT_SUCCESS;
    }

    /* ---- 未知指令 ---- */
    set_reason(reason, reason_size, CMD_ERR_E01);
    return CMD_RESULT_FAIL;
}

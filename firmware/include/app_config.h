/*
 * app_config.h —— 智能教室安防系统 设备端集中配置
 * 对应《系统设计说明书（第8组）》V1.5 §6.1：WiFi、MQTT地址与端口、账号、
 * 教室编号、设备编号、MAC、告警阈值与去抖节流参数的集中配置。
 * 待定项（broker地址、各账号密码等）在 D1 联调日填写，见《MQTT接口文档》v1.2 §14。
 */
#ifndef __APP_CONFIG_H__
#define __APP_CONFIG_H__

/* ================== WiFi 配置 ================== */
#include "app_local_config.h"

/* 每块板卡 MAC 必须唯一（多板共用热点时防互踢，MQTT接口文档 v1.2 §2），末字节区分板卡 */
#define CS_WIFI_MAC             {0x00, 0xdc, 0xb6, 0x90, 0x11, 0x01}

/* ================== MQTT Broker 与账号（D1 联调日填写） ================== */

/* ================== 教室与设备编号 ================== */
#define CS_CLASSROOM_ID         "c101"              /* 本期固定 c101，可改 */
#define CS_DEVICE_ID            "dev-01"            /* 本期单设备 dev-01，可改 */
#define CS_DEVICE_NAME          "1号教室安防主机"

/* ================== 告警参数（设计说明书附录A） ================== */
#define CS_SMOKE_THRESHOLD      30.0f   /* 烟雾告警阈值（%），实测后可调 */
#define CS_SMOKE_DEBOUNCE_CNT   3       /* 连续3个采样周期（约6s）超阈值才判定 */
#define CS_ALARM_COOLDOWN_TICKS 30      /* 同类告警冷却期60s（传感器线程 2s/tick） */
#define CS_DATA_PERIOD_MS       2000    /* data 周期上报 2s */

/* ================== 硬件裁剪开关（按实际到货模块配置） ==================
 * 1=已安装；0=未安装。
 * 未安装的传感器按安全默认值上报（烟雾0%、无人、闭合），不会误触发告警；
 * 未安装的执行器仅维护软件状态（APP/MQTT 上指令仍可正常回执），不再访问硬件；
 * LCD 对未接模块显示"未接"。
 *
 * 当前默认值按【E10智慧农业套件】现状配置：套件已有 ADC/继电器/PWM/LCD，
 * 可直接支撑 烟雾(ADC通道)、门禁(继电器)、通风(PWM) 三类业务；
 * 人体红外、门磁、蜂鸣器、告警灯 默认为未接（0），配齐模块或等效替代后置1。
 *
 * 仅有E10智慧农业套件时的等效替代参考（需指导教师确认）：
 *   烟雾通道   → 土壤湿度/电位器等模拟量接 ADC4（GPIO0_PC4）
 *   门禁继电器 → 复用套件水泵继电器（GPIO0_PA2）
 *   通风       → 复用套件风扇 PWM（PWM7 / GPIO1_PD0）
 *   红外/门磁  → 可用杜邦线短接对应 GPIO 到 GND/3V3 模拟状态变化，但需注意：
 *                门磁未接时保持关闭状态；启用后悬空会读为"开启"
 *   蜂鸣器/告警灯 → 需另配模块（或暂以继电器/LCD 状态代替验证）
 */
#ifndef CS_SMOKE_ENABLED
#define CS_SMOKE_ENABLED        1       /* 烟雾传感器（ADC，可用模拟量通道替代） */
#endif
#ifndef CS_PIR_ENABLED
#define CS_PIR_ENABLED          0       /* 人体红外（未到货，配齐后改1） */
#endif
#ifndef CS_DOOR_ENABLED
#define CS_DOOR_ENABLED         0       /* 门磁（未到货，配齐后改1） */
#endif
#ifndef CS_DOOR_LOCK_ENABLED
#define CS_DOOR_LOCK_ENABLED    1       /* 门禁继电器（复用套件继电器） */
#endif
#ifndef CS_BUZZER_ENABLED
#define CS_BUZZER_ENABLED       0       /* 蜂鸣器（未到货，配齐后改1） */
#endif
#ifndef CS_ALARM_LIGHT_ENABLED
#define CS_ALARM_LIGHT_ENABLED  0       /* 告警灯（未到货，配齐后改1） */
#endif
#ifndef CS_FAN_ENABLED
#define CS_FAN_ENABLED          1       /* 通风风扇（复用套件PWM风扇） */
#endif

/* ================== 引脚与外设配置 ================== */
/* 说明：引脚以指导教师后续说明为准，本文件集中配置，仅改配置不改业务逻辑 */

/* 烟雾传感器 MQ-2：ADC 通道 4 / GPIO0_PC4（原土壤湿度ADC） */
#define CS_SMOKE_ADC_PORT       4
#define CS_SMOKE_ADC_GPIO       GPIO0_PC4

/* 人体红外 HC-SR501：GPIO 输入，高电平=有人 */
#define CS_PIR_GPIO             GPIO0_PB6
#define CS_PIR_ACTIVE_LEVEL     1

/* 门磁：GPIO 输入，高电平=开启（磁铁远离），低电平=闭合 */
#define CS_DOOR_GPIO            GPIO0_PB7
#define CS_DOOR_OPEN_LEVEL      1

/* 门禁继电器：复用原水泵继电器引脚 GPIO0_PA2 */
#define CS_DOOR_LOCK_GPIO       GPIO0_PA2

/* 蜂鸣器 / 告警灯：GPIO 输出，高电平有效 */
#define CS_BUZZER_GPIO          GPIO0_PB0
#define CS_ALARM_LIGHT_GPIO     GPIO0_PB1

/* 通风风扇：PWM7 / GPIO1_PD0（沿用原棚罩风扇驱动，启动即全速） */
#define CS_FAN_PWM_PORT         7
#define CS_FAN_PWM_GPIO         GPIO1_PD0
#define CS_FAN_ON_DUTY_US       20000       /* 启动占空比（us） */
#define CS_FAN_CYCLE_NS         20000000    /* PWM周期（ns） */

#endif /* __APP_CONFIG_H__ */

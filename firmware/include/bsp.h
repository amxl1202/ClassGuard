/*
 * bsp.h —— 板级支持（薄适配层）
 * 传感器：烟雾（ADC）、人体红外、门磁（GPIO 输入）
 * 执行器：门禁继电器、蜂鸣器、告警灯（GPIO 输出）、通风（PWM）
 * 引脚参数集中在 app_config.h，以指导教师后续说明为准（仅改配置不改逻辑）。
 */
#ifndef __BSP_H__
#define __BSP_H__

#include <stdint.h>

/* ================== 传感器 ================== */
void     bsp_sensor_init(void);
float    bsp_get_smoke(void);       /* 烟雾浓度相对值 %（0~100），5次采样平均 */
uint8_t  bsp_get_pir(void);         /* 1=有人 0=无人 */
uint8_t  bsp_get_door(void);        /* 1=开启 0=闭合 */

/* ================== 执行器 ================== */
void     bsp_actuator_init(void);
int      bsp_set_door_lock(uint8_t locked);     /* LZ_HARDWARE_SUCCESS / LZ_HARDWARE_FAILURE */
int      bsp_set_buzzer(uint8_t on);
int      bsp_set_alarm_light(uint8_t on);
int      bsp_set_ventilation(uint8_t on);

#endif /* __BSP_H__ */

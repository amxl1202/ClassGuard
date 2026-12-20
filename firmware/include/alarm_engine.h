/*
 * alarm_engine.h —— 告警引擎（R1~R4 规则、去抖、节流冷却、联动执行）
 * 规则见《MQTT接口文档》v1.2 §7 与《系统设计说明书》§6.3。
 */
#ifndef __ALARM_ENGINE_H__
#define __ALARM_ENGINE_H__

/* 规则判定：由 sensor_thread 每 2s 调用一次（读取最新传感器数据） */
void ae_tick(void);

/* 告警联动执行：由 alarm_thread 每 500ms 调用，将期望状态同步到执行器硬件 */
void ae_apply_linkage(void);

#endif /* __ALARM_ENGINE_H__ */

/*
 * mqtt_client.h —— MQTT 通信模块
 * 职责（设计说明书 §6.2）：MQTT收发、Yield、断线重连状态机、LWT注册、
 * cmd 解析与回执发布。所有 MQTT 发布统一由 mqtt_thread 完成，
 * 其余线程通过 mqtt_enqueue_msg() 入队（未连接时直接丢弃，不缓存不补传）。
 */
#ifndef __MQTT_CLIENT_H__
#define __MQTT_CLIENT_H__

#include <stdint.h>

/*
 * 入队一条待发布消息（payload 为完整JSON字符串）
 * topic：proto_topic_e
 * qos/retain：接口文档约定值（data=QoS0；status=QoS1+retain；alarm/cmd_resp=QoS1）
 */
void mqtt_enqueue_msg(uint8_t topic, const char *payload, uint8_t qos, uint8_t retain);

/* MQTT 线程入口（WiFi连接→MQTT连接→Yield循环→断线退避重连） */
void mqtt_thread_entry(void *args);

/* MQTT 是否已连接 */
uint32_t mqtt_is_connected(void);

#endif /* __MQTT_CLIENT_H__ */

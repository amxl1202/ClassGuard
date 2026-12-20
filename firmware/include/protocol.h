/*
 * protocol.h —— 消息协议层（MQTT接口文档 v1.2）
 * 负责：公共信封（v/classroom_id/device_id/seq/msg_type）构造与解析（基于cJSON）、
 *       alarm_id 生成、cmd 消息解析。
 * 约定：proto_build_* 内部自行加锁读取 g_cs，调用方不得持锁调用。
 */
#ifndef __PROTOCOL_H__
#define __PROTOCOL_H__

#include <stddef.h>
#include <stdint.h>

/* 单条消息JSON最大长度建议值（调用方缓冲区应不小于该值） */
#define PROTO_MSG_BUF_SIZE      512

/* 消息类型（MQTT接口文档 v1.2 §4） */
typedef enum {
    PROTO_TOPIC_DATA = 0,       /* classroom/{cid}/device/{did}/data */
    PROTO_TOPIC_STATUS,         /* classroom/{cid}/device/{did}/status */
    PROTO_TOPIC_ALARM,          /* classroom/{cid}/device/{did}/alarm */
    PROTO_TOPIC_CMD_RESP,       /* classroom/{cid}/device/{did}/cmd_resp */
    PROTO_TOPIC_MAX,
} proto_topic_e;

/* 解析后的 cmd 消息 */
typedef struct {
    char    cmd_id[40];
    char    command[32];
    char    para_value[16];     /* set_mode 的 paras.value */
    uint8_t has_para;
} proto_cmd_t;

/* 构造：返回写入长度（>0），失败返回 -1 */
int proto_build_data(char *buf, size_t size);
int proto_build_status(char *buf, size_t size);
int proto_build_alarm(char *buf, size_t size, uint8_t type, const char *detail, const char *action_taken);
int proto_build_cmd_resp(char *buf, size_t size, const char *cmd_id, const char *result, const char *reason);
int proto_build_lwt(char *buf, size_t size);

/* 解析 cmd 消息（校验 msg_type=cmd），成功返回0，失败返回-1 */
int proto_parse_cmd(const char *payload, size_t len, proto_cmd_t *out);

/* alarm_id 生成：设备端无RTC（接口文档§4），用教室编号+序号保证唯一 */
void proto_gen_alarm_id(char *buf, size_t size);

const char *proto_alarm_type_str(uint8_t type);

#endif /* __PROTOCOL_H__ */

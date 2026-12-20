/*
 * command.h —— 远程指令执行
 * 指令表见《MQTT接口文档》v1.2 §8；所有指令不受工作模式限制。
 */
#ifndef __COMMAND_H__
#define __COMMAND_H__

#include <stddef.h>
#include <stdint.h>

/*
 * 执行一条 cmd 指令
 * 参数：command/para_value/has_para 来自 proto_parse_cmd()
 * 输出：reason 为错误码字符串（E01/E02/E03/I01，成功时为空）
 * 返回：cmd_result_e（success / fail / ignored）
 */
uint8_t cs_execute_command(const char *command, const char *para_value, uint8_t has_para,
                           char *reason, size_t reason_size);

#endif /* __COMMAND_H__ */

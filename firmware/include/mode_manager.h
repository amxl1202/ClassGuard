/*
 * mode_manager.h —— 工作模式管理（armed/disarmed）
 * 仅影响本地自动告警判定（R1~R4），不限制远程指令执行。
 */
#ifndef __MODE_MANAGER_H__
#define __MODE_MANAGER_H__

#include "cs_device.h"

void       mm_set_mode(work_mode_e mode);
work_mode_e mm_get_mode(void);

#endif /* __MODE_MANAGER_H__ */

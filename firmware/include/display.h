/*
 * display.h —— LCD 本地显示（设计说明书 §6.5）
 * 显示内容：教室编号、工作模式、烟雾浓度、执行器状态、网络在线状态。
 */
#ifndef __DISPLAY_H__
#define __DISPLAY_H__

void display_init(void);
void display_refresh(void);

#endif /* __DISPLAY_H__ */

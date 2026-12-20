/*
 * mode_manager.c —— 工作模式管理实现
 */
#include "mode_manager.h"
#include "cs_device.h"

void mm_set_mode(work_mode_e mode)
{
    cs_lock();
    g_cs.work_mode = mode;
    cs_unlock();
}

work_mode_e mm_get_mode(void)
{
    work_mode_e mode;

    cs_lock();
    mode = g_cs.work_mode;
    cs_unlock();
    return mode;
}

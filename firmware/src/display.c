/*
 * display.c —— LCD 本地显示实现（设计说明书 §6.5）
 * 显示内容：教室编号（标题）、工作模式、烟雾浓度、门禁/蜂鸣器/告警灯/通风状态、网络在线状态。
 * 未安装模块（app_config.h 中 CS_xxx_ENABLED=0）显示"未接"。
 * 采用变化检测刷新，仅重绘发生变化的行。
 */
#include <stdio.h>
#include <stdarg.h>
#include "lz_hardware.h"
#include "los_task.h"
#include "lcd.h"
#include "cs_device.h"
#include "app_config.h"
#include "display.h"

#define DISPLAY_FONT_SIZE       24
#define DISPLAY_START_LINE      64

typedef struct {
    uint16_t w;
    uint16_t h;
    uint16_t f_color;
    uint16_t b_color;
    uint8_t  f_size;
    uint8_t  start_line;
} display_param_t;

static display_param_t s_display = {
    .f_color    = LCD_LBBLUE,
    .b_color    = LCD_WHITE,
    .f_size     = DISPLAY_FONT_SIZE,
    .start_line = DISPLAY_START_LINE,
};

typedef struct {
    float   smoke;
    uint8_t door_lock;
    uint8_t buzzer;
    uint8_t alarm_light;
    uint8_t ventilation;
    uint8_t work_mode;
    uint8_t online;
} display_data_t;

static display_data_t s_last = {0};
static uint8_t s_last_valid = 0;

static void display_line(uint8_t line, const char *fmt, ...)
{
    char buf[48];
    va_list ap;

    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);

    Printf_Lcd(0, s_display.start_line + line * s_display.f_size,
               s_display.f_color, s_display.b_color, s_display.f_size,
               E_LCD_SCREEN_ALIGN_LEFT_NOP, "%s", buf);
}

/* ================== 各行绘制（未接模块显示"未接"） ================== */

static void display_line_mode(const display_data_t *d)
{
    display_line(0, "模式:    %s", d->work_mode == WORK_MODE_ARMED ? "布防" : "撤防");
}

static void display_line_smoke(const display_data_t *d)
{
#if CS_SMOKE_ENABLED
    display_line(1, "烟雾:    %5.1f%%", d->smoke);
#else
    (void)d;
    display_line(1, "烟雾:    未接");
#endif
}

static void display_line_door_lock(const display_data_t *d)
{
#if CS_DOOR_LOCK_ENABLED
    display_line(2, "门禁:    %s", d->door_lock == DOOR_LOCKED ? "上锁" : "开锁");
#else
    (void)d;
    display_line(2, "门禁:    未接");
#endif
}

static void display_line_buzzer(const display_data_t *d)
{
#if CS_BUZZER_ENABLED
    display_line(3, "蜂鸣器:  %s", d->buzzer == ON ? "响" : "静");
#else
    (void)d;
    display_line(3, "蜂鸣器:  未接");
#endif
}

static void display_line_alarm_light(const display_data_t *d)
{
#if CS_ALARM_LIGHT_ENABLED
    display_line(4, "告警灯:  %s", d->alarm_light == ON ? "亮" : "灭");
#else
    (void)d;
    display_line(4, "告警灯:  未接");
#endif
}

static void display_line_ventilation(const display_data_t *d)
{
#if CS_FAN_ENABLED
    display_line(5, "通风:    %s", d->ventilation == ON ? "运行" : "停止");
#else
    (void)d;
    display_line(5, "通风:    未接");
#endif
}

static void display_line_network(const display_data_t *d)
{
    display_line(6, "网络:    %s", d->online ? "在线" : "离线");
}

/* ================== 初始化与刷新 ================== */

static void display_title(void)
{
    lcd_fill(0, 0, s_display.w, s_display.h, s_display.b_color);
    Printf_Lcd(0, 12, s_display.f_color, s_display.b_color, 32,
               E_LCD_SCREEN_ALIGN_MID_NOP, "智能教室安防 " CS_CLASSROOM_ID);
    lcd_fill(0, s_display.start_line - 12, s_display.w, s_display.start_line - 4, s_display.f_color);
    lcd_fill(0, s_display.h - 8, s_display.w, s_display.h, s_display.f_color);
}

void display_init(void)
{
    lcd_io_init();
    lcd_init();
    s_display.w = LCD_W;
    s_display.h = LCD_H;
    display_title();
}

void display_refresh(void)
{
    display_data_t cur;

    cs_lock();
    cur.smoke = g_cs.smoke;
    cur.door_lock = g_cs.door_lock;
    cur.buzzer = g_cs.buzzer;
    cur.alarm_light = g_cs.alarm_light;
    cur.ventilation = g_cs.ventilation;
    cur.work_mode = (uint8_t)g_cs.work_mode;
    cur.online = g_cs.online;
    cs_unlock();

    if (s_last_valid == 0) {
        display_line_mode(&cur);
        display_line_smoke(&cur);
        display_line_door_lock(&cur);
        display_line_buzzer(&cur);
        display_line_alarm_light(&cur);
        display_line_ventilation(&cur);
        display_line_network(&cur);
        s_last = cur;
        s_last_valid = 1;
        return;
    }

    if (cur.work_mode != s_last.work_mode) {
        display_line_mode(&cur);
    }
    if (cur.smoke != s_last.smoke) {
        display_line_smoke(&cur);
    }
    if (cur.door_lock != s_last.door_lock) {
        display_line_door_lock(&cur);
    }
    if (cur.buzzer != s_last.buzzer) {
        display_line_buzzer(&cur);
    }
    if (cur.alarm_light != s_last.alarm_light) {
        display_line_alarm_light(&cur);
    }
    if (cur.ventilation != s_last.ventilation) {
        display_line_ventilation(&cur);
    }
    if (cur.online != s_last.online) {
        display_line_network(&cur);
    }

    s_last = cur;
}

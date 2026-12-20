/*
 * bsp.c —— 板级支持（薄适配层）实现
 * 驱动注册方式沿用智慧农业例程（PinctrlInit + LzGpioSetVal/LzGpioGetVal + LzPwmStart），
 * 引脚参数集中在 app_config.h，以指导教师后续说明为准。
 * 各外设按 app_config.h 中的 CS_xxx_ENABLED 开关裁剪：未安装模块不访问硬件。
 */
#include <stdio.h>
#include "bsp.h"
#include "app_config.h"
#include "cs_device.h"
#include "lz_hardware.h"

#define LOG_BSP_TAG     "[bsp] "

/* ================== 烟雾传感器（ADC） ================== */
#if CS_SMOKE_ENABLED

/* GRF_SOC_CON29寄存器（ADC参考电压配置，同智慧农业例程） */
typedef union {
    uint32_t value;
    struct {
        uint16_t grf_saradc_ana_reg_low:  4;
        uint16_t grf_saradc_vol_sel:      1;
        uint16_t grf_saradc_ana_reg_high: 11;
        struct {
            uint16_t grf_saradc_ana_reg_low:  4;
            uint16_t grf_saradc_vol_sel:      1;
            uint16_t grf_saradc_ana_reg_high: 11;
        } rw;
    };
} grf_soc_con29_t;

static Pinctrl g_smoke_pin = {
    .gpio = CS_SMOKE_ADC_GPIO,
    .func = MUX_FUNC1,
    .type = PULL_NONE,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_IN,
    .val  = LZGPIO_LEVEL_KEEP,
};

static uint8_t g_smoke_inited = 0;

static void smoke_init(void)
{
    if (PinctrlInit(g_smoke_pin) != 0) {
        printf(LOG_BSP_TAG"smoke adc pin init failed\n");
        return;
    }
    if (LzSaradcInit() != 0) {
        printf(LOG_BSP_TAG"saradc init failed\n");
        return;
    }

    volatile grf_soc_con29_t *soc = (volatile grf_soc_con29_t *)&GRF->SOC_CON29;
    /* 配置ADC外部参考电压grf_saradc_vol_sel=0，内部参考电压grf_saradc_vol_sel=1，rw对应位写使能 */
    soc->rw.grf_saradc_vol_sel = 1;
    soc->grf_saradc_vol_sel    = 0;
    soc->rw.grf_saradc_vol_sel = 0;

    g_smoke_inited = 1;
}
#endif /* CS_SMOKE_ENABLED */

float bsp_get_smoke(void)
{
#if CS_SMOKE_ENABLED
    uint32_t raw = 0;
    float sum = 0.0f;
    float avg = 0.0f;
    float percent = 0.0f;

    if (g_smoke_inited == 0) {
        return 0.0f;
    }

    for (int i = 0; i < 5; i++) {
        if (LzSaradcReadValue(CS_SMOKE_ADC_PORT, &raw) == 0) {
            sum += (float)raw;
        }
    }
    avg = sum / 5.0f;

    /* 烟雾浓度相对值 %（ADC换算，实测后可调） */
    percent = avg * 100.0f / 1023.0f;
    if (percent > 100.0f) {
        percent = 100.0f;
    }
    if (percent < 0.0f) {
        percent = 0.0f;
    }
    return percent;
#else
    return 0.0f;    /* 未接烟雾传感器：恒为0%，不触发告警 */
#endif
}

/* ================== GPIO 输入（人体红外 / 门磁） ================== */
#if (CS_PIR_ENABLED || CS_DOOR_ENABLED)

static uint8_t gpio_read_level(LzGpioNum gpio, uint8_t *level)
{
    LzGpioLevel val = LZGPIO_LEVEL_LOW;

    if (LzGpioGetVal(gpio, &val) != LZ_HARDWARE_SUCCESS) {
        printf(LOG_BSP_TAG"gpio %d read failed\n", gpio);
        return 0;
    }
    *level = (val == LZGPIO_LEVEL_HIGH) ? 1 : 0;
    return 1;
}
#endif

#if CS_PIR_ENABLED
static Pinctrl g_pir_pin = {
    .gpio = CS_PIR_GPIO,
    .func = MUX_GPIO,
    .type = PULL_DOWN,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_IN,
    .val  = LZGPIO_LEVEL_KEEP,
};
#endif

#if CS_DOOR_ENABLED
static Pinctrl g_door_pin = {
    .gpio = CS_DOOR_GPIO,
    .func = MUX_GPIO,
    .type = PULL_UP,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_IN,
    .val  = LZGPIO_LEVEL_KEEP,
};
#endif

uint8_t bsp_get_pir(void)
{
#if CS_PIR_ENABLED
    uint8_t level = 0;

    if (gpio_read_level(CS_PIR_GPIO, &level) == 0) {
        return 0;
    }
    return (level == CS_PIR_ACTIVE_LEVEL) ? 1 : 0;
#else
    return 0;       /* 未接人体红外：恒为无人 */
#endif
}

uint8_t bsp_get_door(void)
{
#if CS_DOOR_ENABLED
    uint8_t level = 0;

    if (gpio_read_level(CS_DOOR_GPIO, &level) == 0) {
        return 0;
    }
    return (level == CS_DOOR_OPEN_LEVEL) ? 1 : 0;
#else
    return 0;       /* 未接门磁：恒为闭合 */
#endif
}

/* ================== 执行器（GPIO 输出） ================== */
#if CS_DOOR_LOCK_ENABLED
static Pinctrl g_door_lock_pin = {
    .gpio = CS_DOOR_LOCK_GPIO,
    .func = MUX_GPIO,
    .type = PULL_UP,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_OUT,
    .val  = LZGPIO_LEVEL_LOW,
};
#endif

#if CS_BUZZER_ENABLED
static Pinctrl g_buzzer_pin = {
    .gpio = CS_BUZZER_GPIO,
    .func = MUX_GPIO,
    .type = PULL_NONE,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_OUT,
    .val  = LZGPIO_LEVEL_LOW,
};
#endif

#if CS_ALARM_LIGHT_ENABLED
static Pinctrl g_alarm_light_pin = {
    .gpio = CS_ALARM_LIGHT_GPIO,
    .func = MUX_GPIO,
    .type = PULL_NONE,
    .drv  = DRIVE_KEEP,
    .dir  = LZGPIO_DIR_OUT,
    .val  = LZGPIO_LEVEL_LOW,
};
#endif

int bsp_set_door_lock(uint8_t locked)
{
#if CS_DOOR_LOCK_ENABLED
    int ret = LzGpioSetVal(CS_DOOR_LOCK_GPIO, locked ? LZGPIO_LEVEL_HIGH : LZGPIO_LEVEL_LOW);
    return (ret == LZ_HARDWARE_SUCCESS) ? LZ_HARDWARE_SUCCESS : LZ_HARDWARE_FAILURE;
#else
    (void)locked;
    return LZ_HARDWARE_SUCCESS;     /* 未接门禁：仅软件状态生效 */
#endif
}

int bsp_set_buzzer(uint8_t on)
{
#if CS_BUZZER_ENABLED
    int ret = LzGpioSetVal(CS_BUZZER_GPIO, on ? LZGPIO_LEVEL_HIGH : LZGPIO_LEVEL_LOW);
    return (ret == LZ_HARDWARE_SUCCESS) ? LZ_HARDWARE_SUCCESS : LZ_HARDWARE_FAILURE;
#else
    (void)on;
    return LZ_HARDWARE_SUCCESS;     /* 未接蜂鸣器：仅软件状态生效 */
#endif
}

int bsp_set_alarm_light(uint8_t on)
{
#if CS_ALARM_LIGHT_ENABLED
    int ret = LzGpioSetVal(CS_ALARM_LIGHT_GPIO, on ? LZGPIO_LEVEL_HIGH : LZGPIO_LEVEL_LOW);
    return (ret == LZ_HARDWARE_SUCCESS) ? LZ_HARDWARE_SUCCESS : LZ_HARDWARE_FAILURE;
#else
    (void)on;
    return LZ_HARDWARE_SUCCESS;     /* 未接告警灯：仅软件状态生效 */
#endif
}

/* ================== 通风风扇（PWM） ================== */
#if CS_FAN_ENABLED
static PwmBusIo g_fan_pwmio = {
    .pwm  = {
        .gpio = CS_FAN_PWM_GPIO,
        .func = MUX_FUNC1,
        .type = PULL_DOWN,
        .drv  = DRIVE_KEEP,
        .dir  = LZGPIO_DIR_KEEP,
        .val  = LZGPIO_LEVEL_KEEP,
    },
    .id   = FUNC_ID_PWM7,
    .mode = FUNC_MODE_NONE,
};

static uint8_t g_fan_inited = 0;

static void fan_init(void)
{
    if (PwmIoInit(g_fan_pwmio) != 0) {
        printf(LOG_BSP_TAG"fan pwm io init failed\n");
        return;
    }
    if (LzPwmInit(CS_FAN_PWM_PORT) != 0) {
        printf(LOG_BSP_TAG"fan pwm init failed\n");
        return;
    }
    LzPwmStop(CS_FAN_PWM_PORT);

    g_fan_inited = 1;
}
#endif

int bsp_set_ventilation(uint8_t on)
{
#if CS_FAN_ENABLED
    if (g_fan_inited == 0) {
        return LZ_HARDWARE_FAILURE;
    }

    if (on) {
        if (LzPwmStart(CS_FAN_PWM_PORT, CS_FAN_ON_DUTY_US * 1000, CS_FAN_CYCLE_NS) != 0) {
            printf(LOG_BSP_TAG"fan start failed\n");
            return LZ_HARDWARE_FAILURE;
        }
    } else {
        /* 彻底停止PWM输出，风扇断电停转（沿用农业例程修正） */
        if (LzPwmStop(CS_FAN_PWM_PORT) != 0) {
            printf(LOG_BSP_TAG"fan stop failed\n");
            return LZ_HARDWARE_FAILURE;
        }
    }
    return LZ_HARDWARE_SUCCESS;
#else
    (void)on;
    return LZ_HARDWARE_SUCCESS;     /* 未接通风：仅软件状态生效 */
#endif
}

/* ================== 初始化 ================== */

void bsp_sensor_init(void)
{
#if CS_SMOKE_ENABLED
    smoke_init();
#endif

#if CS_PIR_ENABLED
    if (PinctrlInit(g_pir_pin) != 0) {
        printf(LOG_BSP_TAG"pir pin init failed\n");
    }
#endif
#if CS_DOOR_ENABLED
    if (PinctrlInit(g_door_pin) != 0) {
        printf(LOG_BSP_TAG"door pin init failed\n");
    }
#endif
}

void bsp_actuator_init(void)
{
#if CS_DOOR_LOCK_ENABLED
    if (PinctrlInit(g_door_lock_pin) != 0) {
        printf(LOG_BSP_TAG"door lock pin init failed\n");
    }
    bsp_set_door_lock(DOOR_UNLOCKED);
#endif

#if CS_BUZZER_ENABLED
    if (PinctrlInit(g_buzzer_pin) != 0) {
        printf(LOG_BSP_TAG"buzzer pin init failed\n");
    }
    bsp_set_buzzer(OFF);
#endif

#if CS_ALARM_LIGHT_ENABLED
    if (PinctrlInit(g_alarm_light_pin) != 0) {
        printf(LOG_BSP_TAG"alarm light pin init failed\n");
    }
    bsp_set_alarm_light(OFF);
#endif

#if CS_FAN_ENABLED
    fan_init();
#endif
}

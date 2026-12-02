#include <inttypes.h>
#include "sdkconfig.h"
#include "driver/gpio.h"
#include "driver/ledc.h"
#include "esp_check.h"
#include "esp_log.h"
#include "esp_rom_sys.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/task.h"
#include "auto_light.h"
#include "rgb_light.h"
#include "control_state.h"
#include "ble_link.h"

#define SAMPLE_INTERVAL_MS 100
#define ECHO_TIMEOUT_MS 35
#define DISTINCT(a, b) _Static_assert((a) != (b), "TRIG, ECHO, R, G, B need distinct GPIOs")
DISTINCT(CONFIG_UFO_TRIG_GPIO, CONFIG_UFO_ECHO_GPIO);
DISTINCT(CONFIG_UFO_TRIG_GPIO, CONFIG_UFO_RED_GPIO);
DISTINCT(CONFIG_UFO_TRIG_GPIO, CONFIG_UFO_GREEN_GPIO);
DISTINCT(CONFIG_UFO_TRIG_GPIO, CONFIG_UFO_BLUE_GPIO);
DISTINCT(CONFIG_UFO_ECHO_GPIO, CONFIG_UFO_RED_GPIO);
DISTINCT(CONFIG_UFO_ECHO_GPIO, CONFIG_UFO_GREEN_GPIO);
DISTINCT(CONFIG_UFO_ECHO_GPIO, CONFIG_UFO_BLUE_GPIO);
DISTINCT(CONFIG_UFO_RED_GPIO, CONFIG_UFO_GREEN_GPIO);
DISTINCT(CONFIG_UFO_RED_GPIO, CONFIG_UFO_BLUE_GPIO);
DISTINCT(CONFIG_UFO_GREEN_GPIO, CONFIG_UFO_BLUE_GPIO);

_Static_assert(CONFIG_UFO_AUTO_OFF_SECONDS == 10 || CONFIG_UFO_AUTO_OFF_SECONDS == 30 ||
               CONFIG_UFO_AUTO_OFF_SECONDS == 60, "BLE auto-off supports 10, 30 or 60 seconds");
#ifdef CONFIG_UFO_RGB_COMMON_ANODE
static const bool common_anode = true;
#else
static const bool common_anode = false;
#endif

static const char *TAG = "ufo_auto";
static QueueHandle_t echo_queue;
static portMUX_TYPE echo_lock = portMUX_INITIALIZER_UNLOCKED;
static int64_t rise_us;
static bool capture_enabled;

typedef struct {
    int64_t started_us;
    int64_t width_us;
} echo_pulse_t;

// No busy wait for ECHO: capture both edges and wake the measuring task.
// No ESP_INTR_FLAG_IRAM: GPIO/queue handlers may reside in flash in this version.
static void echo_isr(void *arg)
{
    (void)arg;
    const int level = gpio_get_level(CONFIG_UFO_ECHO_GPIO);
    const int64_t now = esp_timer_get_time();
    echo_pulse_t pulse = {0};
    bool complete = false;
    portENTER_CRITICAL_ISR(&echo_lock);
    if (capture_enabled) {
        if (level) {
            rise_us = now;
        } else if (rise_us > 0) {
            pulse.started_us = rise_us;
            pulse.width_us = now - rise_us;
            rise_us = 0;
            capture_enabled = false;
            complete = true;
        }
    }
    portEXIT_CRITICAL_ISR(&echo_lock);
    if (complete) {
        BaseType_t wake = pdFALSE;
        xQueueSendFromISR(echo_queue, &pulse, &wake);
        if (wake) {
            portYIELD_FROM_ISR();
        }
    }
}

static bool measure_distance(float *distance_cm)
{
    portENTER_CRITICAL(&echo_lock);
    capture_enabled = false;
    rise_us = 0;
    portEXIT_CRITICAL(&echo_lock);
    echo_pulse_t pulse;
    while (xQueueReceive(echo_queue, &pulse, 0) == pdTRUE) {}
    // A stuck-high/disconnected input must never become an approach event.
    if (gpio_get_level(CONFIG_UFO_ECHO_GPIO)) {
        return false;
    }
    ESP_ERROR_CHECK(gpio_set_level(CONFIG_UFO_TRIG_GPIO, 0));
    esp_rom_delay_us(2);
    const int64_t triggered_us = esp_timer_get_time();
    portENTER_CRITICAL(&echo_lock);
    capture_enabled = true;
    portEXIT_CRITICAL(&echo_lock);
    ESP_ERROR_CHECK(gpio_set_level(CONFIG_UFO_TRIG_GPIO, 1));
    esp_rom_delay_us(10);
    ESP_ERROR_CHECK(gpio_set_level(CONFIG_UFO_TRIG_GPIO, 0));

    const bool received = xQueueReceive(echo_queue, &pulse,
                                       pdMS_TO_TICKS(ECHO_TIMEOUT_MS)) == pdTRUE;
    portENTER_CRITICAL(&echo_lock);
    capture_enabled = false;
    rise_us = 0;
    portEXIT_CRITICAL(&echo_lock);
    if (!received || pulse.started_us < triggered_us ||
        pulse.width_us <= 0 || pulse.width_us > 24000) {
        return false;
    }
    *distance_cm = (float)pulse.width_us / 58.0f;
    return *distance_cm >= 2.0f && *distance_cm <= 400.0f;
}

static void set_light(const ufo_control_t *state)
{
    const uint8_t values[] = {state->color.r, state->color.g, state->color.b};
    for (unsigned i = 0; i < 3; i++) {
        const uint32_t duty = rgb_channel_duty(values[i], ufo_brightness_percent(state->brightness),
                                               state->automatic.led_on);
        ESP_ERROR_CHECK(ledc_set_duty(LEDC_LOW_SPEED_MODE, (ledc_channel_t)i, duty));
        ESP_ERROR_CHECK(ledc_update_duty(LEDC_LOW_SPEED_MODE, (ledc_channel_t)i));
    }
}

void app_main(void)
{
    ESP_ERROR_CHECK(GPIO_IS_VALID_OUTPUT_GPIO(CONFIG_UFO_TRIG_GPIO) &&
                    GPIO_IS_VALID_GPIO(CONFIG_UFO_ECHO_GPIO) &&
                    GPIO_IS_VALID_OUTPUT_GPIO(CONFIG_UFO_RED_GPIO) &&
                    GPIO_IS_VALID_OUTPUT_GPIO(CONFIG_UFO_GREEN_GPIO) &&
                    GPIO_IS_VALID_OUTPUT_GPIO(CONFIG_UFO_BLUE_GPIO) ?
                    ESP_OK : ESP_ERR_INVALID_ARG);

    // Initialize LED OFF before starting sensor acquisition.
    const ledc_timer_config_t timer = {
        .speed_mode = LEDC_LOW_SPEED_MODE,
        .duty_resolution = LEDC_TIMER_10_BIT,
        .timer_num = LEDC_TIMER_0,
        .freq_hz = 5000,
        .clk_cfg = LEDC_AUTO_CLK,
    };
    ESP_ERROR_CHECK(ledc_timer_config(&timer));
    const int rgb_pins[] = {CONFIG_UFO_RED_GPIO, CONFIG_UFO_GREEN_GPIO, CONFIG_UFO_BLUE_GPIO};
    for (unsigned i = 0; i < 3; i++) {
        const ledc_channel_config_t led = {
            .gpio_num = rgb_pins[i],
            .speed_mode = LEDC_LOW_SPEED_MODE,
            .channel = (ledc_channel_t)i,
            .intr_type = LEDC_INTR_DISABLE,
            .timer_sel = LEDC_TIMER_0,
            .duty = 0,
            .hpoint = 0,
            // Invert the waveform, not the numeric duty, so OFF is constant HIGH
            // for common anode (no residual 1/1024 on-pulse).
            .flags.output_invert = common_anode,
        };
        ESP_ERROR_CHECK(ledc_channel_config(&led));
    }

    const gpio_config_t trig = {
        .pin_bit_mask = 1ULL << CONFIG_UFO_TRIG_GPIO,
        .mode = GPIO_MODE_OUTPUT,
        .intr_type = GPIO_INTR_DISABLE,
    };
    ESP_ERROR_CHECK(gpio_config(&trig));
    ESP_ERROR_CHECK(gpio_set_level(CONFIG_UFO_TRIG_GPIO, 0));
    const gpio_config_t echo = {
        .pin_bit_mask = 1ULL << CONFIG_UFO_ECHO_GPIO,
        .mode = GPIO_MODE_INPUT,
        .pull_down_en = GPIO_PULLDOWN_ENABLE,
        .intr_type = GPIO_INTR_ANYEDGE,
    };
    ESP_ERROR_CHECK(gpio_config(&echo));
    echo_queue = xQueueCreate(2, sizeof(echo_pulse_t));
    ESP_ERROR_CHECK(echo_queue ? ESP_OK : ESP_ERR_NO_MEM);
    ESP_ERROR_CHECK(gpio_install_isr_service(0));
    ESP_ERROR_CHECK(gpio_isr_handler_add(CONFIG_UFO_ECHO_GPIO, echo_isr, NULL));

    ESP_LOGI(TAG, "AUTO: TRIG=%d ECHO=%d R=%d G=%d B=%d; threshold=%dcm timeout=%ds confirm=%d",
             CONFIG_UFO_TRIG_GPIO, CONFIG_UFO_ECHO_GPIO,
             CONFIG_UFO_RED_GPIO, CONFIG_UFO_GREEN_GPIO, CONFIG_UFO_BLUE_GPIO,
             CONFIG_UFO_DETECT_CM, CONFIG_UFO_AUTO_OFF_SECONDS,
             CONFIG_UFO_CONFIRM_SAMPLES);
    ESP_LOGI(TAG, "RGB=%u,%u,%u brightness=%d%% common_%s",
             UFO_AUTO_RED, UFO_AUTO_GREEN, UFO_AUTO_BLUE,
             CONFIG_UFO_BRIGHTNESS_PERCENT, common_anode ? "anode" : "cathode");
    vTaskDelay(pdMS_TO_TICKS(100));
    ufo_control_t state = {
        .seconds = CONFIG_UFO_AUTO_OFF_SECONDS,
        .brightness = CONFIG_UFO_BRIGHTNESS_PERCENT <= 30 ? 0 :
                      CONFIG_UFO_BRIGHTNESS_PERCENT <= 65 ? 1 : 2,
        .color = {UFO_AUTO_RED, UFO_AUTO_GREEN, UFO_AUTO_BLUE},
        .manual_color = {CONFIG_UFO_COLOR_RED, CONFIG_UFO_COLOR_GREEN, CONFIG_UFO_COLOR_BLUE},
    };
    uint8_t packet[UFO_STATE_SIZE];
    ufo_control_encode(&state, esp_timer_get_time(), packet);
    ufo_ble_init(packet);
    unsigned log_counter = 0;
    while (true) {
        const bool was_on = state.automatic.led_on;
        ufo_command_t command;
        // Drain commands in order and acknowledge every applied/rejected transaction.
        while (ufo_ble_take_command(&command)) {
            ufo_control_apply(&state, &command);
            set_light(&state);
            ufo_control_encode(&state, esp_timer_get_time(), packet);
            ufo_ble_publish(packet, esp_timer_get_time());
            ESP_LOGI(TAG, "BLE command=%u result=%u mode=%s RGB=%u,%u,%u brightness=%u%% power=%s",
                     command.sequence, state.result, state.manual ? "manual" : "auto",
                     state.color.r, state.color.g, state.color.b,
                     ufo_brightness_percent(state.brightness), state.automatic.led_on ? "ON" : "OFF");
        }
        float cm = 0;
        const bool valid = measure_distance(&cm);
        const int64_t now = esp_timer_get_time();
        ufo_control_measure(&state, valid, cm, now, CONFIG_UFO_DETECT_CM, CONFIG_UFO_CONFIRM_SAMPLES);
        set_light(&state);
        ufo_control_encode(&state, now, packet);
        ufo_ble_publish(packet, now);
        if (state.automatic.led_on != was_on) {
            ESP_LOGI(TAG, "LED %s", state.automatic.led_on ? "ON" : "OFF");
        }
        if (log_counter++ % 10 == 0) {
            if (valid) {
                ESP_LOGI(TAG, "distance=%.1fcm LED=%s", (double)cm,
                         state.automatic.led_on ? "ON" : "OFF");
            } else {
                ESP_LOGW(TAG, "No valid echo (timeout/stuck/out of range); LED=%s",
                         state.automatic.led_on ? "ON" : "OFF");
            }
        }
        // Wait AFTER acquisition: no catch-up bursts; triggers always >100ms apart.
        vTaskDelay(pdMS_TO_TICKS(SAMPLE_INTERVAL_MS));
    }
}

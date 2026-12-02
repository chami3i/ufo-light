#pragma once
#include <stddef.h>
#include "auto_light.h"
#include "rgb_light.h"

#define UFO_COMMAND_SIZE 11
#define UFO_STATE_SIZE 14
#define UFO_AUTO_RED 0
#define UFO_AUTO_GREEN 255
#define UFO_AUTO_BLUE 100
enum { UFO_MODE = 1, UFO_POWER = 2, UFO_BRIGHTNESS = 4, UFO_COLOR = 8, UFO_TIMEOUT = 16 };
typedef struct {
    uint16_t sequence;
    uint8_t mask, manual, power, brightness, seconds;
    rgb_color_t color;
} ufo_command_t;
typedef struct {
    auto_light_t automatic;
    bool manual;
    uint8_t brightness, seconds;
    rgb_color_t color;
    rgb_color_t manual_color;
    bool distance_valid;
    float distance_cm;
    uint16_t acknowledged;
    uint8_t result; // 0=no command, 1=applied, 2=manual power/color rejected in Auto
} ufo_control_t;

bool ufo_command_decode(const uint8_t *bytes, size_t length, ufo_command_t *command);
bool ufo_control_apply(ufo_control_t *state, const ufo_command_t *command);
void ufo_control_measure(ufo_control_t *state, bool valid, float cm, int64_t now_us,
                         float threshold, unsigned confirmation_samples);
void ufo_control_encode(const ufo_control_t *state, int64_t now_us, uint8_t packet[UFO_STATE_SIZE]);
unsigned ufo_brightness_percent(uint8_t level);

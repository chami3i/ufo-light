#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint8_t r;
    uint8_t g;
    uint8_t b;
} rgb_color_t;

// Logical 10-bit PWM duty. Physical polarity is handled by LEDC output_invert.
uint32_t rgb_channel_duty(uint8_t value, unsigned brightness_percent, bool on);

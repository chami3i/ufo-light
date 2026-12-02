#pragma once

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    bool led_on;
    unsigned near_samples;
    int64_t last_detected_us;
} auto_light_t;

// now_us must be monotonic. Invalid/missing echoes do not refresh detection.
void auto_light_step(auto_light_t *state, bool valid, float distance_cm,
                     int64_t now_us, float threshold_cm, unsigned confirm_samples,
                     int64_t off_delay_us);

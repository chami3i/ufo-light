#include "auto_light.h"
#include <math.h>

void auto_light_step(auto_light_t *state, bool valid, float distance_cm,
                     int64_t now_us, float threshold_cm, unsigned confirm_samples,
                     int64_t off_delay_us)
{
    const bool near = valid && isfinite(distance_cm) && distance_cm >= 2.0f &&
                      distance_cm <= threshold_cm && distance_cm <= 400.0f;
    if (near) {
        if (state->near_samples < confirm_samples) {
            state->near_samples++;
        }
        if (state->near_samples >= confirm_samples) {
            state->led_on = true;
            state->last_detected_us = now_us;
        }
    } else {
        state->near_samples = 0;
    }
    if (state->led_on && now_us - state->last_detected_us >= off_delay_us) {
        state->led_on = false;
    }
}

#include "control_state.h"
#include <math.h>

bool ufo_command_decode(const uint8_t *b, size_t length, ufo_command_t *c)
{
    if (length != UFO_COMMAND_SIZE || b[0] != 1 || (b[1] == 0 && b[2] == 0) ||
        b[3] == 0 || (b[3] & ~31) != 0) return false;
    if (((b[3] & UFO_MODE) && b[4] > 1) ||
        ((b[3] & UFO_POWER) && b[5] > 1) ||
        ((b[3] & UFO_BRIGHTNESS) && b[6] > 2) ||
        ((b[3] & UFO_TIMEOUT) && b[10] != 10 && b[10] != 30 && b[10] != 60)) return false;
    *c = (ufo_command_t){
        .sequence = (uint16_t)b[1] | (uint16_t)b[2] << 8,
        .mask = b[3], .manual = b[4], .power = b[5], .brightness = b[6],
        .color = {b[7], b[8], b[9]}, .seconds = b[10],
    };
    return true;
}

bool ufo_control_apply(ufo_control_t *s, const ufo_command_t *c)
{
    const bool manual = (c->mask & UFO_MODE) ? c->manual : s->manual;
    s->acknowledged = c->sequence;
    if (!manual && (c->mask & (UFO_POWER | UFO_COLOR))) { s->result = 2; return false; }
    if (s->manual) s->manual_color = s->color;
    if (s->manual && !manual) s->automatic = (auto_light_t){0};
    s->manual = manual;
    s->color = manual ? s->manual_color : (rgb_color_t){UFO_AUTO_RED, UFO_AUTO_GREEN, UFO_AUTO_BLUE};
    if (c->mask & UFO_POWER) s->automatic.led_on = c->power;
    if (c->mask & UFO_BRIGHTNESS) s->brightness = c->brightness;
    if (c->mask & UFO_COLOR) { s->color = c->color; s->manual_color = c->color; }
    if (c->mask & UFO_TIMEOUT) s->seconds = c->seconds;
    s->result = 1;
    return true;
}

void ufo_control_measure(ufo_control_t *s, bool valid, float cm, int64_t now_us,
                         float threshold, unsigned confirmation_samples)
{
    s->distance_valid = valid && isfinite(cm) && cm >= 2 && cm <= 400;
    s->distance_cm = s->distance_valid ? cm : 0;
    if (!s->manual) {
        s->color = (rgb_color_t){UFO_AUTO_RED, UFO_AUTO_GREEN, UFO_AUTO_BLUE};
        auto_light_step(&s->automatic, s->distance_valid, cm, now_us,
                        threshold, confirmation_samples, (int64_t)s->seconds * 1000000);
    }
}

void ufo_control_encode(const ufo_control_t *s, int64_t now_us, uint8_t b[UFO_STATE_SIZE])
{
    uint16_t distance = s->distance_valid ? (uint16_t)(s->distance_cm * 10 + .5f) : UINT16_MAX;
    int64_t remaining = (int64_t)s->seconds * 1000000 - (now_us - s->automatic.last_detected_us);
    uint8_t seconds = 0;
    if (!s->manual && s->automatic.led_on && remaining > 0) {
        seconds = (uint8_t)((remaining + 999999) / 1000000);
        if (seconds > s->seconds) seconds = s->seconds;
    }
    const uint8_t packet[UFO_STATE_SIZE] = {
        1, s->manual, s->automatic.led_on, s->brightness,
        s->color.r, s->color.g, s->color.b, s->seconds,
        distance & 255, distance >> 8, seconds,
        s->acknowledged & 255, s->acknowledged >> 8, s->result,
    };
    for (unsigned i = 0; i < UFO_STATE_SIZE; i++) b[i] = packet[i];
}

unsigned ufo_brightness_percent(uint8_t level)
{
    const unsigned levels[] = {30, 65, 100};
    return level < 3 ? levels[level] : 0;
}

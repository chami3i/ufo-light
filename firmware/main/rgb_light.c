#include "rgb_light.h"

uint32_t rgb_channel_duty(uint8_t value, unsigned brightness_percent, bool on)
{
    if (brightness_percent > 100) {
        brightness_percent = 100;
    }
    const uint32_t duty = on ?
        (1023U * value * brightness_percent + 12750U) / 25500U : 0;
    return duty;
}

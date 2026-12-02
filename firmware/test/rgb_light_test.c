#include <assert.h>
#include <stdio.h>
#include "rgb_light.h"

int main(void)
{
    for (unsigned channel = 0; channel <= 255; channel++) {
        for (unsigned brightness = 0; brightness <= 100; brightness++) {
            uint32_t normal = rgb_channel_duty(channel, brightness, true);
            assert(normal <= 1023);
            assert(rgb_channel_duty(channel, brightness, false) == 0);
            if (channel > 0) {
                assert(normal >= rgb_channel_duty(channel - 1, brightness, true));
            }
        }
    }
    assert(rgb_channel_duty(255, 100, true) == 1023);
    assert(rgb_channel_duty(255, 50, true) == 512);
    assert(rgb_channel_duty(0, 100, true) == 0);
    assert(rgb_channel_duty(255, 999, true) == 1023);
    puts("PASS: RGB scaling, brightness, OFF, bounds and monotonicity");
}

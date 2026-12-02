#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "auto_light.h"

static void step(auto_light_t *s, bool valid, float cm, int64_t us)
{
    auto_light_step(s, valid, cm, us, 40.0f, 2, 10000000);
}

int main(void)
{
    auto_light_t s = {0};
    step(&s, true, 40, 100000);
    assert(!s.led_on); // Reject a single spike.
    step(&s, true, 40, 200000);
    assert(s.led_on);
    step(&s, true, 20, 1000000); // Refresh last detection.
    step(&s, true, 41, 10999999);
    assert(s.led_on);
    step(&s, true, 41, 11000000);
    assert(!s.led_on); // Exactly 10 seconds after last valid near sample.

    s = (auto_light_t){0};
    step(&s, true, 10, 100000);
    step(&s, false, 0, 200000); // Invalid echo breaks confirmation.
    step(&s, true, 10, 300000);
    assert(!s.led_on);
    step(&s, true, 10, 400000);
    assert(s.led_on);
    step(&s, false, 0, 10400000);
    assert(!s.led_on); // Sensor failure still allows automatic switch-off.

    const float invalid[] = {0, -1, 1.9f, 400.1f, NAN, INFINITY};
    for (unsigned i = 0; i < sizeof(invalid) / sizeof(invalid[0]); i++) {
        s = (auto_light_t){0};
        step(&s, true, invalid[i], 100000);
        step(&s, true, invalid[i], 200000);
        assert(!s.led_on);
    }
    s = (auto_light_t){0};
    for (int64_t us = 0; us <= 60000000; us += 100000) {
        step(&s, true, 2, us);
    }
    assert(s.led_on); // Remains on while an object is near, including at 2cm.
    puts("PASS: boundary, confirmation, refresh, timeout, invalid echo, continuous presence");
}

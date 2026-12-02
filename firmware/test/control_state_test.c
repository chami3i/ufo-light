#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "control_state.h"

int main(void)
{
    ufo_control_t state = {.seconds = 10, .brightness = 2, .color = {0, 255, 100}};
    uint8_t snapshot[UFO_STATE_SIZE];
    ufo_control_encode(&state, 0, snapshot);
    const uint8_t initial[] = {1,0,0,2,0,255,100,10,255,255,0,0,0,0};
    assert(memcmp(snapshot, initial, UFO_STATE_SIZE) == 0);

    // Shared fixture with Swift tests: atomic manual + power + RGB + brightness + timer.
    uint8_t packet[] = {1,0x34,0x12,31,1,1,0,1,2,3,60};
    ufo_command_t command;
    assert(ufo_command_decode(packet, sizeof packet, &command));
    assert(command.sequence == 0x1234);
    assert(ufo_control_apply(&state, &command));
    ufo_control_measure(&state, true, 25.4f, 100000000, 40, 2);
    ufo_control_encode(&state, 100000000, snapshot);
    const uint8_t manual[] = {1,1,1,0,1,2,3,60,254,0,0,0x34,0x12,1};
    assert(memcmp(snapshot, manual, UFO_STATE_SIZE) == 0);
    ufo_control_measure(&state, false, 0, 999000000, 40, 2);
    assert(state.automatic.led_on); // Manual survives missing sensor and timer.

    command = (ufo_command_t){.sequence=2, .mask=UFO_MODE | UFO_TIMEOUT, .manual=0, .seconds=10};
    assert(ufo_control_apply(&state, &command));
    ufo_control_measure(&state, true, 20, 1000000000, 40, 2);
    assert(!state.automatic.led_on); // Auto return requires confirmation again.
    ufo_control_measure(&state, true, 20, 1000100000, 40, 2);
    assert(state.automatic.led_on);
    ufo_control_measure(&state, true, 100, 1000200000, 40, 2);
    ufo_control_encode(&state, 1000200000, snapshot);
    assert(snapshot[10] == 10);
    ufo_control_measure(&state, false, 0, 1010100000, 40, 2);
    assert(!state.automatic.led_on);

    rgb_color_t before = state.color;
    command = (ufo_command_t){.sequence=3, .mask=UFO_POWER | UFO_COLOR, .power=1, .color={255,0,0}};
    assert(!ufo_control_apply(&state, &command));
    assert(state.result == 2 && !state.automatic.led_on && !memcmp(&state.color,&before,sizeof before));
    command = (ufo_command_t){.sequence=4, .mask=UFO_COLOR, .color={255,0,0}};
    assert(!ufo_control_apply(&state, &command)); // Auto color cannot be changed, even over BLE.
    assert(state.color.r == 0 && state.color.g == 255 && state.color.b == 100);
    command.mask = UFO_MODE | UFO_COLOR; command.manual = 1;
    assert(ufo_control_apply(&state, &command));
    assert(!state.automatic.led_on && state.color.r == 255);
    // Replacing the default green with a primary color must clear old channels.
    command = (ufo_command_t){.sequence=5, .mask=UFO_COLOR, .color={0,0,255}};
    assert(ufo_control_apply(&state, &command));
    assert(state.color.r == 0 && state.color.g == 0 && state.color.b == 255);
    command = (ufo_command_t){.sequence=6, .mask=UFO_COLOR, .color={255,0,0}};
    assert(ufo_control_apply(&state, &command));
    assert(state.color.r == 255 && state.color.g == 0 && state.color.b == 0);

    command = (ufo_command_t){.sequence=7, .mask=UFO_MODE, .manual=0};
    assert(ufo_control_apply(&state, &command));
    assert(state.color.r == 0 && state.color.g == 255 && state.color.b == 100);
    ufo_control_measure(&state, true, 20, 1020000000, 40, 2);
    ufo_control_measure(&state, true, 20, 1020100000, 40, 2);
    ufo_control_encode(&state, 1020100000, snapshot);
    assert(snapshot[4] == 0 && snapshot[5] == 255 && snapshot[6] == 100);
    command = (ufo_command_t){.sequence=8, .mask=UFO_MODE, .manual=1};
    assert(ufo_control_apply(&state, &command));
    assert(state.color.r == 255 && state.color.g == 0 && state.color.b == 0); // Restore manual red.

    assert(!ufo_command_decode(packet, 10, &command));
    packet[0] = 2; assert(!ufo_command_decode(packet, 11, &command)); packet[0] = 1;
    packet[3] = 32; assert(!ufo_command_decode(packet, 11, &command)); packet[3] = 31;
    packet[6] = 3; assert(!ufo_command_decode(packet, 11, &command)); packet[6] = 0;
    packet[10] = 11; assert(!ufo_command_decode(packet, 11, &command)); packet[10] = 60;
    packet[1] = packet[2] = 0; assert(!ufo_command_decode(packet, 11, &command));
    assert(ufo_brightness_percent(0)==30 && ufo_brightness_percent(1)==65 && ufo_brightness_percent(2)==100);
    puts("PASS: BLE fixtures, atomic commands, manual/auto, timer, rejection, bounds");
}

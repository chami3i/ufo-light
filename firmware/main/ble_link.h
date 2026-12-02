#pragma once
#include "control_state.h"

void ufo_ble_init(const uint8_t initial[UFO_STATE_SIZE]);
bool ufo_ble_take_command(ufo_command_t *command);
void ufo_ble_publish(const uint8_t state[UFO_STATE_SIZE], int64_t now_us);

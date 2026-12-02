idf_component_register(SRCS "main.c" "auto_light.c" "rgb_light.c" "control_state.c" "ble_link.c"
                       INCLUDE_DIRS "."
                       PRIV_REQUIRES esp_driver_gpio esp_driver_ledc esp_timer esp_rom bt nvs_flash)

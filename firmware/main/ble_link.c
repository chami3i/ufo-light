#include "ble_link.h"
#include <string.h>
#include "esp_log.h"
#include "esp_check.h"
#include "nvs_flash.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "host/ble_hs.h"
#include "host/util/util.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

// A7E00001/2/3-6A0F-4F85-9A76-88F145C95DB2; NimBLE uses little-endian UUID bytes.
#define UFO_UUID(id) BLE_UUID128_INIT(0xb2,0x5d,0xc9,0x45,0xf1,0x88,0x76,0x9a,0x85,0x4f,0x0f,0x6a,id,0x00,0xe0,0xa7)
static const ble_uuid128_t service_uuid = UFO_UUID(1);
static const ble_uuid128_t command_uuid = UFO_UUID(2);
static const ble_uuid128_t state_uuid = UFO_UUID(3);
static const char *TAG = "ufo_ble";
static QueueHandle_t commands;
static portMUX_TYPE lock = portMUX_INITIALIZER_UNLOCKED;
static uint8_t latest[UFO_STATE_SIZE];
static uint16_t connection = BLE_HS_CONN_HANDLE_NONE, state_handle;
static bool subscribed;
static uint8_t own_address_type;
static int64_t last_notification;

static void notify_snapshot(void)
{
    uint8_t packet[UFO_STATE_SIZE];
    uint16_t handle;
    bool enabled;
    portENTER_CRITICAL(&lock);
    memcpy(packet, latest, sizeof packet);
    handle = connection;
    enabled = subscribed;
    portEXIT_CRITICAL(&lock);
    if (!enabled || handle == BLE_HS_CONN_HANDLE_NONE) return;
    struct os_mbuf *om = ble_hs_mbuf_from_flat(packet, sizeof packet);
    if (om) {
        int rc = ble_gatts_notify_custom(handle, state_handle, om); // Always consumes om.
        if (rc && rc != BLE_HS_ENOTCONN) ESP_LOGD(TAG, "notify rc=%d", rc);
    }
}

static int access_value(uint16_t conn, uint16_t attr, struct ble_gatt_access_ctxt *ctx, void *arg)
{
    (void)conn; (void)attr;
    if (arg && ctx->op == BLE_GATT_ACCESS_OP_READ_CHR) {
        uint8_t packet[UFO_STATE_SIZE];
        portENTER_CRITICAL(&lock);
        memcpy(packet, latest, sizeof packet);
        portEXIT_CRITICAL(&lock);
        return os_mbuf_append(ctx->om, packet, sizeof packet) ? BLE_ATT_ERR_INSUFFICIENT_RES : 0;
    }
    if (!arg && ctx->op == BLE_GATT_ACCESS_OP_WRITE_CHR) {
        uint8_t packet[UFO_COMMAND_SIZE];
        uint16_t length = 0;
        ufo_command_t command;
        if (OS_MBUF_PKTLEN(ctx->om) != sizeof packet ||
            ble_hs_mbuf_to_flat(ctx->om, packet, sizeof packet, &length) ||
            !ufo_command_decode(packet, length, &command)) return BLE_ATT_ERR_INVALID_ATTR_VALUE_LEN;
        // GPIO/state mutation is serialized in the sensor task, never in BLE callbacks.
        return xQueueSend(commands, &command, 0) == pdTRUE ? 0 : BLE_ATT_ERR_INSUFFICIENT_RES;
    }
    return BLE_ATT_ERR_UNLIKELY;
}

static const struct ble_gatt_svc_def services[] = {
    {
        .type = BLE_GATT_SVC_TYPE_PRIMARY,
        .uuid = &service_uuid.u,
        .characteristics = (struct ble_gatt_chr_def[]) {
            {.uuid = &command_uuid.u, .access_cb = access_value, .flags = BLE_GATT_CHR_F_WRITE},
            {.uuid = &state_uuid.u, .access_cb = access_value, .arg = (void *)1,
             .flags = BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_NOTIFY, .val_handle = &state_handle},
            {0},
        },
    },
    {0},
};

static void advertise(void);
static int gap_event(struct ble_gap_event *event, void *arg)
{
    (void)arg;
    switch (event->type) {
    case BLE_GAP_EVENT_CONNECT:
        if (!event->connect.status) {
            portENTER_CRITICAL(&lock);
            connection = event->connect.conn_handle;
            subscribed = false;
            portEXIT_CRITICAL(&lock);
            ESP_LOGI(TAG, "Connected");
        } else advertise();
        break;
    case BLE_GAP_EVENT_DISCONNECT:
        portENTER_CRITICAL(&lock);
        connection = BLE_HS_CONN_HANDLE_NONE;
        subscribed = false;
        portEXIT_CRITICAL(&lock);
        ESP_LOGI(TAG, "Disconnected; sensor control continues");
        advertise();
        break;
    case BLE_GAP_EVENT_SUBSCRIBE:
        if (event->subscribe.attr_handle == state_handle) {
            portENTER_CRITICAL(&lock);
            subscribed = event->subscribe.cur_notify;
            portEXIT_CRITICAL(&lock);
            notify_snapshot();
        }
        break;
    case BLE_GAP_EVENT_ADV_COMPLETE:
        advertise();
        break;
    default: break;
    }
    return 0;
}

static void advertise(void)
{
    struct ble_hs_adv_fields fields = {0};
    fields.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
    fields.uuids128 = (ble_uuid128_t *)&service_uuid;
    fields.num_uuids128 = 1;
    fields.uuids128_is_complete = 1;
    int rc = ble_gap_adv_set_fields(&fields);
    if (rc) { ESP_LOGE(TAG, "advertising fields rc=%d", rc); return; }
    struct ble_hs_adv_fields response = {0};
    response.name = (const uint8_t *)"ufo-light";
    response.name_len = strlen("ufo-light");
    response.name_is_complete = 1;
    rc = ble_gap_adv_rsp_set_fields(&response);
    if (rc) { ESP_LOGE(TAG, "scan response rc=%d", rc); return; }
    struct ble_gap_adv_params params = {0};
    params.conn_mode = BLE_GAP_CONN_MODE_UND;
    params.disc_mode = BLE_GAP_DISC_MODE_GEN;
    rc = ble_gap_adv_start(own_address_type, NULL, BLE_HS_FOREVER, &params, gap_event, NULL);
    if (rc) ESP_LOGE(TAG, "advertising start rc=%d", rc);
    else ESP_LOGI(TAG, "Advertising as ufo-light");
}

static void on_sync(void)
{
    if (ble_hs_util_ensure_addr(0) || ble_hs_id_infer_auto(0, &own_address_type)) {
        ESP_LOGE(TAG, "No BLE address"); return;
    }
    advertise();
}
static void on_reset(int reason)
{
    portENTER_CRITICAL(&lock);
    connection = BLE_HS_CONN_HANDLE_NONE;
    subscribed = false;
    portEXIT_CRITICAL(&lock);
    ESP_LOGE(TAG, "Host reset reason=%d", reason);
}
static void host_task(void *param)
{
    (void)param;
    nimble_port_run();
    nimble_port_freertos_deinit();
}

void ufo_ble_init(const uint8_t initial[UFO_STATE_SIZE])
{
    commands = xQueueCreate(8, sizeof(ufo_command_t));
    ESP_ERROR_CHECK(commands ? ESP_OK : ESP_ERR_NO_MEM);
    memcpy(latest, initial, sizeof latest);
    ESP_ERROR_CHECK(nvs_flash_init()); // Do not erase existing NVS automatically.
    ESP_ERROR_CHECK(nimble_port_init());
    ble_hs_cfg.sync_cb = on_sync;
    ble_hs_cfg.reset_cb = on_reset;
    ble_svc_gap_init();
    ble_svc_gatt_init();
    ESP_ERROR_CHECK(ble_svc_gap_device_name_set("ufo-light") == 0 ? ESP_OK : ESP_FAIL);
    ESP_ERROR_CHECK(ble_gatts_count_cfg(services) == 0 ? ESP_OK : ESP_FAIL);
    ESP_ERROR_CHECK(ble_gatts_add_svcs(services) == 0 ? ESP_OK : ESP_FAIL);
    nimble_port_freertos_init(host_task);
}
bool ufo_ble_take_command(ufo_command_t *command)
{
    return xQueueReceive(commands, command, 0) == pdTRUE;
}
void ufo_ble_publish(const uint8_t packet[UFO_STATE_SIZE], int64_t now_us)
{
    portENTER_CRITICAL(&lock);
    bool changed = memcmp(latest, packet, 8) || memcmp(latest + 11, packet + 11, 3);
    memcpy(latest, packet, sizeof latest);
    portEXIT_CRITICAL(&lock);
    if (changed || now_us - last_notification >= 500000) {
        last_notification = now_us;
        notify_snapshot();
    }
}

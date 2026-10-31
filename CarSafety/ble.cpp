#include "ble.h"
#include <NimBLEDevice.h>
#include <esp_mac.h>
#include "ble_logic.h"
#include "config.h"

static const char* const SERVICE_UUID = "7E1A0001-5A4E-4B8F-9C3D-2F6B1C0A7E01";
static const char* const STATUS_UUID  = "7E1A0002-5A4E-4B8F-9C3D-2F6B1C0A7E01";
static const char* const COMMAND_UUID = "7E1A0003-5A4E-4B8F-9C3D-2F6B1C0A7E01";
static const char* const LOG_UUID     = "7E1A0004-5A4E-4B8F-9C3D-2F6B1C0A7E01";

static CommandHandlers commandHandlers;
static QueueHandle_t commandQueue = nullptr;
static NimBLECharacteristic* statusChar = nullptr;
static NimBLECharacteristic* logChar = nullptr;
static volatile bool linkSecure = false;   // ghi ở tác vụ NimBLE, đọc ở vòng lặp chính

// Các callback dưới đây chạy trên tác vụ NimBLE: không đụng engine, nhật ký hay Preferences ở đây.
class ServerEvents : public NimBLEServerCallbacks {
  void onAuthenticationComplete(NimBLEConnInfo& info) override {
    // Chỉ máy đã nhập đúng mã mới tính là nối; sai mã thì trả sóng cho máy khác
    linkSecure = info.isEncrypted() && info.isAuthenticated();
    if (!linkSecure) NimBLEDevice::getServer()->disconnect(info.getConnHandle());
  }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int) override { linkSecure = false; }
};

class CommandEvents : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override {
    const NimBLEAttValue v = c->getValue();
    if (v.size() == COMMAND_SIZE) xQueueSend(commandQueue, v.data(), 0);   // hàng đợi đầy thì bỏ lệnh
  }
};

static ServerEvents serverEvents;
static CommandEvents commandEvents;

bool bleBegin(const CommandHandlers& handlers) {
  commandHandlers = handlers;
  commandQueue = xQueueCreate(BLE_COMMAND_QUEUE, COMMAND_SIZE);
  if (commandQueue == nullptr) return false;

  uint8_t mac[6];
  esp_read_mac(mac, ESP_MAC_BT);
  char name[BLE_NAME_SIZE];
  bleDeviceName(mac, name);
  if (!NimBLEDevice::init(name)) return false;

  NimBLEDevice::setMTU(BLE_MTU);
  NimBLEDevice::setSecurityAuth(true, true, true);   // bonding, chống nghe lén có mã, LE Secure
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);
  NimBLEDevice::setSecurityPasskey(BLE_PASSKEY);

  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(&serverEvents);
  server->advertiseOnDisconnect(true);               // thư viện mặc định không quảng bá lại

  // _AUTHEN cùng _ENC: máy không nhập mã (ghép "just works") vẫn bị từ chối
  NimBLEService* service = server->createService(SERVICE_UUID);
  statusChar = service->createCharacteristic(
      STATUS_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY |
                       NIMBLE_PROPERTY::READ_ENC | NIMBLE_PROPERTY::READ_AUTHEN);
  NimBLECharacteristic* commandChar = service->createCharacteristic(
      COMMAND_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC | NIMBLE_PROPERTY::WRITE_AUTHEN);
  commandChar->setCallbacks(&commandEvents);
  logChar = service->createCharacteristic(
      LOG_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::READ_ENC | NIMBLE_PROPERTY::READ_AUTHEN);
  service->start();

  // UUID 128 bit chiếm gần hết gói quảng bá: tên phải nằm ở gói phản hồi quét, bật trước setName
  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->enableScanResponse(true);
  adv->addServiceUUID(SERVICE_UUID);
  adv->setName(name);
  return adv->start();
}

void bleProcessCommands() {
  if (commandQueue == nullptr) return;
  uint8_t data[COMMAND_SIZE];
  while (xQueueReceive(commandQueue, data, 0) == pdTRUE) {
    protocolHandleCommand(data, COMMAND_SIZE, commandHandlers);
  }
}

bool bleConnected() { return linkSecure; }

void bleSetStatus(const uint8_t frame[STATUS_FRAME_SIZE]) {
  if (statusChar == nullptr) return;
  statusChar->setValue(frame, STATUS_FRAME_SIZE);
  if (linkSecure) statusChar->notify();
}

void bleSetLog(const uint8_t* data, size_t len) {
  if (logChar != nullptr) logChar->setValue(data, len);
}

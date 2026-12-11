/*
 * NhaKinh ESP32 v2 — Phòng ngủ + Phòng khách/Bếp + Sân vườn
 * OLED SSD1306 0.96" + AUTO/MANUAL + Cửa servo + Cảnh báo cháy
 *
 * ── PINOUT (ESP32 DevKit — tránh strapping GPIO2/5/12/15) ──────────────
 *  OLED SSD1306 I2C SDA/SCL ...... GPIO21 / GPIO22   (giữ như code cũ)
 *  DHT11 (phòng ngủ) ............. GPIO14            (giữ như code cũ)
 *  MQ5 gas AO (khách + bếp) ...... GPIO34 (ADC1)     đã phân áp 2×10k, tối đa 3.3V
 *  MQ135 CO2 AO (phòng ngủ) ...... GPIO35 (ADC1)     đã phân áp 2×10k, tối đa 3.3V, MỚI
 *  Độ ẩm đất AO (sân vườn) ....... GPIO32 (ADC1)     analog, theo ngưỡng App, MỚI
 *  Cảm biến lửa DO ............... GPIO4             MỚI (mức LOW = có lửa)
 *  LDR DO (phòng khách) .......... GPIO33            (giữ như code cũ)
 *  Còi phòng khách ............... GPIO25            (giữ như code cũ)
 *  Còi phòng ngủ ................. GPIO23            MỚI
 *  Servo SG90 cửa chính .......... GPIO13            (giữ như code cũ)
 *  Relay1 → QUẠT HÚT ............. GPIO26            (dây quạt cũ, topic nhakinh_led1)
 *  Relay2 → ĐÈN phòng khách ...... GPIO27            (dây đèn cũ, topic nhakinh_fan_livingroom)
 *  Relay3 → MÁY BƠM tưới cây ..... GPIO19            MỚI
 *  Nút BOOT trên mạch ............ GPIO0             giữ 5 giây → phát WiFi cấu hình
 *  Lưu ý: chỉ dùng ADC1 (GPIO32..39) cho analog vì ADC2 không đọc được khi bật WiFi.
 *
 * ── HOẠT ĐỘNG ───────────────────────────────────────────────────────────
 *  AUTO  : MQ5 > ngưỡng → bật quạt hút + CẢ 2 CÒI kêu | MQ135 > ngưỡng → còi phòng ngủ kêu
 *          LDR tối → bật đèn, sáng → tắt | Đất khô → bật bơm, đất ẩm → tắt bơm
 *  MANUAL: bật/tắt tay từng thiết bị (quạt hút, đèn, bơm, 2 còi) và chỉnh góc
 *          servo từ App, cảm biến không ghi đè.
 *  MQ    : MQ5 và MQ135 cần làm nóng → trong MQ_WARMUP_MS (60s) đầu sau khi cấp
 *          điện chỉ đọc và hiển thị, KHÔNG báo gas/CO2, không bật quạt hút/còi.
 *  Còi   : 2 còi dùng mạch kích NPN → mức LOW = KÊU, HIGH = TẮT.
 *  LỬA   : có lửa → CẢ 2 CÒI kêu cùng lúc, ở CẢ AUTO và MANUAL (an toàn cháy
 *          được ưu tiên cao nhất). Hết lửa 3 giây → còi trở về trạng thái cũ.
 *  Cửa   : chỉ mở/đóng theo lệnh App (topic door / face) như code cũ.
 *  WiFi  : chưa lưu WiFi nào → phát WiFi "NhaKinh" ngay. Mất WiFi / không tìm
 *          thấy / không vào được WiFi đã lưu → thử kết nối lại trong 30 giây, vẫn
 *          không được thì phát WiFi "NhaKinh" (vào 192.168.4.1 để cài).
 *          Giữ nút BOOT 5 giây (sau khi mạch đã chạy) → xoá WiFi đã lưu
 *          và phát WiFi cấu hình. Không giữ BOOT lúc bấm EN/cắm điện (vào chế độ nạp code).
 *
 * ── MQTT (tên topic giống code cũ, thêm thiết bị mới theo cùng kiểu) ──────
 *  cmnd/nhakinh_mode/POWER                AUTO | MANUAL
 *  cmnd/nhakinh_rules/SET                 JSON ngưỡng (xem handleRulesPayload)
 *  cmnd/nhakinh_led1/POWER                ON|OFF  quạt hút        (chỉ MANUAL)
 *  cmnd/nhakinh_fan_livingroom/POWER      ON|OFF  đèn phòng khách (chỉ MANUAL)
 *  cmnd/nhakinh_pump_garden/POWER         ON|OFF  máy bơm         (chỉ MANUAL)  MỚI
 *  cmnd/nhakinh_buzzer_livingroom/POWER   ON|OFF  còi phòng khách (chỉ MANUAL)  MỚI
 *  cmnd/nhakinh_buzzer_bedroom/POWER      ON|OFF  còi phòng ngủ   (chỉ MANUAL)  MỚI
 *  cmnd/nhakinh_door_livingroom1/POWER    OPEN|CLOSE|<góc 0..180>
 *  cmnd/nhakinh_face_livingroom/POWER     tên người hoặc JSON {"name":"..."}
 *  tele/<thiết bị>/status             trạng thái gửi lên App
 *    mới: nhakinh_co2_bedroom, nhakinh_flame_livingroom, nhakinh_soil_garden,
 *         nhakinh_pump_garden, nhakinh_buzzer_livingroom, nhakinh_buzzer_bedroom
 *
 * Thư viện Arduino IDE (ESP32):
 *  Adafruit GFX, Adafruit SSD1306, DHT sensor library,
 *  WebSockets by Links2004, MQTTPubSubClient, ESP32Servo, DNSServer (built-in)
 */

#include <WiFi.h>
#include <WebServer.h>
#include <DNSServer.h>
#include <EEPROM.h>
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#include <WebSocketsClient.h>
#include <MQTTPubSubClient.h>
#include "DHT.h"
#include <ESP32Servo.h>

// Buffer MQTT mặc định chỉ 128 — JSON rules/vitals bị cắt → rule mobile không xuống ESP
using MqttClient512 = arduino::mqtt::PubSubClient<512>;

// ─── Chân kết nối ────────────────────────────────────────────
#define PIN_OLED_SDA  21
#define PIN_OLED_SCL  22
#define PIN_DHT       14   // DHT11 phòng ngủ
#define PIN_GAS       34   // MQ5 chân AO (ADC1) — phòng khách + bếp
#define PIN_CO2       35   // MQ135 chân AO (ADC1) — phòng ngủ
#define PIN_SOIL      32   // cảm biến độ ẩm đất chân AO (ADC1, analog)
#define PIN_FLAME      4   // cảm biến lửa chân DO
#define PIN_LDR       33   // quang trở chân DO
#define PIN_BUZZER1   25   // còi phòng khách
#define PIN_BUZZER2   23   // còi phòng ngủ
#define PIN_DOOR      13   // servo SG90 cửa chính
#define PIN_RELAY1    26   // QUẠT HÚT   (topic led1 — giữ dây quạt cũ)
#define PIN_RELAY2    27   // ĐÈN khách  (topic fan  — giữ dây đèn cũ)
#define PIN_RELAY3    19   // MÁY BƠM
#define PIN_BOOT       0   // nút BOOT có sẵn trên mạch

#define DHTTYPE      DHT11
#define RELAY_ON     HIGH
#define RELAY_OFF    LOW
#define FLAME_ACTIVE LOW   // đa số module lửa: DO = LOW khi thấy lửa. Ngược thì đổi HIGH.
#define LDR_DARK     HIGH  // giữ như code cũ: DO = HIGH khi tối
// Còi kích qua transistor NPN: chân ESP32 xuống LOW thì còi KÊU, HIGH thì TẮT.
// Nếu sau này đổi sang còi kích mức HIGH thì chỉ cần đảo 2 dòng này.
#define BUZZER_ON    LOW
#define BUZZER_OFF   HIGH
/** Đất (analog): module độ ẩm đất thường cho giá trị CAO khi ĐẤT KHÔ.
 *  Giá trị >= ngưỡng App (soilThreshold) → đất khô → bật bơm.
 *  Nếu module của bạn ngược (khô = thấp) thì đổi thành 1. */
#define SOIL_INVERT  0

#define OLED_ADDR    0x3C   // thường 0x3C; một số module 0x3D
#define SCREEN_W     128
#define SCREEN_H     64
#define OLED_RESET   -1
/** Xoay nội dung OLED: 0 = bình thường, 2 = xoay 180°.
 *  Đã đổi 2 → 0 (11/12) vì màn trên mô hình gắn ngược. Ngược lại thì đổi về 2. */
#define OLED_ROTATION 0

#define AP_SSID      "NhaKinh"
#define AP_PASSWORD  ""
IPAddress apIP(192, 168, 4, 1);
const byte DNS_PORT = 53;

#define MQTT_HOST    "mqtt.duynguyen.io.vn"
#define MQTT_PORT    443
#define MQTT_PATH    "/mqtt"
#define CHIP_ID      "nhakinh"

// Thiết bị cũ — giữ nguyên tên để App đang dùng vẫn chạy
#define DEV_TEMP     "nhakinh_temp_livingroom"   // DHT11 (nay đặt ở phòng ngủ)
#define DEV_HUMI     "nhakinh_humi_living_room"
#define DEV_RELAY1   "nhakinh_led1"              // quạt hút
#define DEV_RELAY2   "nhakinh_fan_livingroom"    // đèn phòng khách
#define DEV_DOOR     "nhakinh_door_livingroom1"
#define DEV_FACE     "nhakinh_face_livingroom"
#define DEV_GAS      "nhakinh_gas_livingroom"    // MQ5
#define DEV_LDR      "nhakinh_ldr_livingroom"
#define DEV_MODE     "nhakinh_mode"
#define DEV_RULES    "nhakinh_rules"
#define DEV_VITALS   "nhakinh_vitals"
// Thiết bị mới — đặt tên cùng kiểu <CHIP_ID>_<thiết bị>_<phòng>
#define DEV_RELAY3   "nhakinh_pump_garden"
#define DEV_BUZZER1  "nhakinh_buzzer_livingroom"
#define DEV_BUZZER2  "nhakinh_buzzer_bedroom"
#define DEV_CO2      "nhakinh_co2_bedroom"
#define DEV_FLAME    "nhakinh_flame_livingroom"
#define DEV_SOIL     "nhakinh_soil_garden"

#define EEPROM_SIZE  512
#define MAX_WIFI     5
#define RULES_EEPROM_ADDR 400
#define RULES_MAGIC  0xB4   // đổi mã này → lần nạp đầu nạp lại cài đặt mặc định (mode AUTO)

struct WifiEntry { char ssid[32]; char pass[32]; };
WifiEntry wifiList[MAX_WIFI];
int wifiCount = 0;

enum ControlMode : uint8_t { MODE_MANUAL = 0, MODE_AUTO = 1 };

struct AutoRules {
  uint8_t  magic;
  uint8_t  mode;           // MODE_MANUAL / MODE_AUTO — set từ App
  uint8_t  darkLightOn;    // 1: AUTO bật đèn khi tối
  uint16_t gasThreshold;   // MQ5, thang 0..1023 → bật quạt hút
  uint16_t co2Threshold;   // MQ135, thang 0..1023 → còi phòng ngủ
  uint16_t soilThreshold;  // độ khô đất, thang 0..1023 → bật bơm
  uint8_t  doorHoldSec;    // mở cửa bằng lệnh OPEN giữ bao nhiêu giây rồi đóng
};

AutoRules rules;

#define TELEMETRY_MS    5000
#define SENSOR_FAST_MS   400
#define HEARTBEAT_MS   30000
#define RECONNECT_MS   10000   // mất WiFi: cứ 10s thử vào lại 1 lần
#define WIFI_FAIL_PORTAL_MS 30000UL  // thử 30s không được → phát WiFi "NhaKinh"
#define OLED_MS          400
#define DOOR_OPEN_ANGLE   90
#define DOOR_CLOSE_ANGLE   0
#define ADC_RAW_MAX     4095   // ESP32 ADC 12-bit
#define ADC_MAX         1023   // scale về 0..1023 để giữ tương thích App cũ
#define GAS_ADC_MAX     ADC_MAX
// Vùng trễ: báo khi >= ngưỡng, chỉ hết báo khi < (ngưỡng - HYST) → thiết bị
// không bật/tắt liên tục khi giá trị dao động sát ngưỡng.
#define GAS_HYST         30
#define CO2_HYST         30
#define SOIL_HYST        60
#define FLAME_HOLD_MS  3000    // hết thấy lửa 3s mới tắt còi
#define BOOT_HOLD_MS   5000    // giữ BOOT 5s
// Thời gian làm nóng MQ5/MQ135 sau khi cấp điện. Datasheet khuyên càng lâu càng
// chính xác; mô hình dùng 60s. Muốn lâu hơn thì tăng (vd 180000 = 3 phút).
#define MQ_WARMUP_MS  60000UL

Servo servoDoor;
WebServer webServer(80);
DNSServer dnsServer;
WebSocketsClient wsClient;
MqttClient512 mqttClient;
Adafruit_SSD1306 display(SCREEN_W, SCREEN_H, &Wire, OLED_RESET);
DHT dht(PIN_DHT, DHTTYPE);

bool portalActive = false;
bool oledOk = false;
int doorAngle = 0;
String relay1State = "OFF";   // quạt hút
String relay2State = "OFF";   // đèn
String relay3State = "OFF";   // bơm
bool buzzer1Want = false;     // còi khách: trạng thái do AUTO/MANUAL yêu cầu
bool buzzer2Want = false;     // còi ngủ
bool buzzer1Out = false;      // trạng thái thật trên chân (đã tính cả báo cháy)
bool buzzer2Out = false;
bool isGasAlert = false;
bool isCo2Alert = false;
bool isSoilDry = false;
int lastSoilRaw = 0;
bool isFlame = false;
bool isDark = false;
bool doorAutoClose = false;
unsigned long doorCloseAt = 0;
unsigned long lastFlameSeen = 0;
char lastFaceName[24] = "";
unsigned long faceMsgUntil = 0;
float lastTemp = NAN;
float lastHumi = NAN;
int lastGasRaw = 0;
int lastCo2Raw = 0;
bool gasLooksDigital = false;  // ADC chỉ 0/1023 → thường nối nhầm DO thay vì AO
uint8_t oledPage = 0;
unsigned long lastPageFlip = 0;
unsigned long showRulesUntil = 0;
unsigned long bootPressedAt = 0;   // 0 = không giữ nút BOOT

unsigned long lastTelemetry = 0;
unsigned long lastFastRead = 0;
unsigned long lastHeartbeat = 0;
unsigned long lastReconnect = 0;
unsigned long lastOled = 0;
int wifiTryIdx = 0;
unsigned long wifiLostSince = 0;   // lúc bắt đầu mất WiFi (0 = đang có WiFi)

void saveRules();
void loadRules();
void pubMode();
void pubRules();
void pubVitals();
void pubBuzzers();
void applyAutoLogic();
void updateBuzzers();
void mqttCallback(const String& topicStr, const String& payload);

// ─── Relay / Servo (giống code cũ, thêm relay 3) ─────────────
String relayRead(uint8_t pin) {
  return (digitalRead(pin) == RELAY_ON) ? "ON" : "OFF";
}

void setRelay(uint8_t pin, bool on) {
  digitalWrite(pin, on ? RELAY_ON : RELAY_OFF);
  if (pin == PIN_RELAY1) relay1State = on ? "ON" : "OFF";
  if (pin == PIN_RELAY2) relay2State = on ? "ON" : "OFF";
  if (pin == PIN_RELAY3) relay3State = on ? "ON" : "OFF";
}

void adjustDoorAngle(int angle) {
  doorAngle = constrain(angle, 0, 180);
  servoDoor.write(doorAngle);
}

void closeDoorNow() {
  doorAutoClose = false;
  doorCloseAt = 0;
  adjustDoorAngle(DOOR_CLOSE_ANGLE);
}

unsigned long doorHoldMs() {
  uint8_t sec = rules.doorHoldSec;
  if (sec < 1) sec = 5;
  if (sec > 60) sec = 60;
  return (unsigned long)sec * 1000UL;
}

void openDoorForAccess(const char* who) {
  if (who && who[0]) {
    strncpy(lastFaceName, who, sizeof(lastFaceName) - 1);
    lastFaceName[sizeof(lastFaceName) - 1] = '\0';
  } else {
    strncpy(lastFaceName, "Guest", sizeof(lastFaceName) - 1);
  }
  faceMsgUntil = millis() + 4000;
  adjustDoorAngle(DOOR_OPEN_ANGLE);
  doorAutoClose = true;
  doorCloseAt = millis() + doorHoldMs();
  Serial.printf("Door OPEN by %s hold=%us\n", lastFaceName, (unsigned)rules.doorHoldSec);
}

/**
 * Đọc MQ5 / MQ135 (tín hiệu đã phân áp về 0..3.3V) — giống readGasScaled() của code cũ:
 * lấy trung bình 16 lần, scale ADC 12-bit 0..4095 → 0..1023 để giữ thang ngưỡng của App.
 * looksDigital (nếu khác nullptr): báo khi giá trị nhảy 0↔1023 → nghi nối nhầm DO.
 */
int readMqScaled(uint8_t pin, bool* looksDigital) {
  long sum = 0;
  int gmin = ADC_MAX, gmax = 0;
  const int n = 16;
  for (int i = 0; i < n; i++) {
    delay(1);
    int raw12 = analogRead(pin);
    if (raw12 < 0) raw12 = 0;
    if (raw12 > ADC_RAW_MAX) raw12 = ADC_RAW_MAX;
    int raw = (raw12 * ADC_MAX) / ADC_RAW_MAX;
    sum += raw;
    if (raw < gmin) gmin = raw;
    if (raw > gmax) gmax = raw;
  }
  if (looksDigital) *looksDigital = ((gmax - gmin) > 700);
  return (int)(sum / n);
}

/** MQ đã làm nóng đủ chưa (tính từ lúc cấp điện). */
bool mqReady() { return millis() >= MQ_WARMUP_MS; }
int mqWarmupLeftSec() { return mqReady() ? 0 : (int)((MQ_WARMUP_MS - millis()) / 1000UL) + 1; }

/** Vùng trễ dùng chung: đang báo thì chỉ tắt khi < ngưỡng - hyst. */
bool thresholdWithHyst(bool current, int value, int threshold, int hyst) {
  int offLevel = threshold - hyst;
  if (offLevel < 0) offLevel = 0;
  return current ? (value >= offLevel) : (value >= threshold);
}

// ─── Còi (còi chip active: chỉ HIGH/LOW, không tone()) ───────
/** Bíp ngắn xác nhận trên còi phòng khách, xong trả còi về trạng thái đang có. */
void beep(uint16_t ms = 80) {
  digitalWrite(PIN_BUZZER1, BUZZER_ON);
  delay(ms);
  digitalWrite(PIN_BUZZER1, buzzer1Out ? BUZZER_ON : BUZZER_OFF);
}

/**
 * Xuất trạng thái 2 còi ra chân.
 * Có lửa → cả 2 còi kêu (mọi chế độ). Không có lửa → theo buzzerXWant (AUTO/MANUAL).
 */
void updateBuzzers() {
  bool b1 = isFlame || buzzer1Want;
  bool b2 = isFlame || buzzer2Want;
  digitalWrite(PIN_BUZZER1, b1 ? BUZZER_ON : BUZZER_OFF);
  digitalWrite(PIN_BUZZER2, b2 ? BUZZER_ON : BUZZER_OFF);
  if (b1 != buzzer1Out || b2 != buzzer2Out) {
    buzzer1Out = b1;
    buzzer2Out = b2;
    pubBuzzers();
  }
}

// ─── Rules (EEPROM) ──────────────────────────────────────────
void defaultRules() {
  rules.magic = RULES_MAGIC;
  rules.mode = MODE_AUTO;      // mặc định AUTO khi vừa nạp code
  rules.darkLightOn = 1;
  rules.gasThreshold = 200;    // ngưỡng gas mặc định (thang 0..1023)
  rules.co2Threshold = 50;     // ngưỡng CO2 mặc định (thang 0..1023)
  rules.soilThreshold = 600;   // ngưỡng đất khô mặc định (thang 0..1023)
  rules.doorHoldSec = 5;
}

void saveRules() {
  rules.magic = RULES_MAGIC;
  EEPROM.begin(EEPROM_SIZE);
  EEPROM.put(RULES_EEPROM_ADDR, rules);
  EEPROM.commit();
  EEPROM.end();
}

void loadRules() {
  EEPROM.begin(EEPROM_SIZE);
  EEPROM.get(RULES_EEPROM_ADDR, rules);
  EEPROM.end();
  if (rules.magic != RULES_MAGIC) {
    defaultRules();
    saveRules();
  }
  if (rules.gasThreshold > ADC_MAX) rules.gasThreshold = ADC_MAX;
  if (rules.co2Threshold > ADC_MAX) rules.co2Threshold = ADC_MAX;
  if (rules.soilThreshold > ADC_MAX) rules.soilThreshold = ADC_MAX;
  if (rules.doorHoldSec < 1 || rules.doorHoldSec > 60) rules.doorHoldSec = 5;
}

// ─── OLED ────────────────────────────────────────────────────
void drawRoundBadge(int x, int y, int w, int h, const char* txt, bool on) {
  if (on) {
    display.fillRoundRect(x, y, w, h, 3, SSD1306_WHITE);
    display.setTextColor(SSD1306_BLACK);
  } else {
    display.drawRoundRect(x, y, w, h, 3, SSD1306_WHITE);
    display.setTextColor(SSD1306_WHITE);
  }
  display.setCursor(x + 4, y + 2);
  display.print(txt);
  display.setTextColor(SSD1306_WHITE);
}

void oledInit() {
  Wire.begin(PIN_OLED_SDA, PIN_OLED_SCL);
  oledOk = display.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR);
  if (!oledOk) {
    Serial.println(F("OLED SSD1306 not found"));
    return;
  }
  display.setRotation(OLED_ROTATION);
  display.clearDisplay();
  display.setTextSize(1);
  display.setTextColor(SSD1306_WHITE);
  display.setCursor(18, 18);
  display.println(F("NhaKinh"));
  display.setCursor(10, 34);
  display.println(F("Dang khoi dong..."));
  display.drawRoundRect(4, 8, 120, 48, 6, SSD1306_WHITE);
  display.display();
}

void oledDrawPortal() {
  display.clearDisplay();
  display.drawRoundRect(0, 0, 128, 64, 4, SSD1306_WHITE);
  display.setCursor(28, 8);
  display.println(F("WiFi PORTAL"));
  display.drawFastHLine(8, 20, 112, SSD1306_WHITE);
  display.setCursor(10, 28);
  display.println(F("SSID: NhaKinh"));
  display.setCursor(10, 42);
  display.println(F("192.168.4.1"));
}

/** Màn hình báo cháy — đè lên mọi trang khi có lửa. */
void oledDrawFire() {
  display.clearDisplay();
  display.fillRect(0, 0, 128, 64, SSD1306_WHITE);
  display.setTextColor(SSD1306_BLACK);
  display.setTextSize(2);
  display.setCursor(10, 8);
  display.print(F("CANH BAO"));
  display.setCursor(34, 30);
  display.print(F("CHAY!"));
  display.setTextSize(1);
  display.setCursor(16, 52);
  display.print(F("Co lua - coi bat"));
  display.setTextColor(SSD1306_WHITE);
}

/** Trang chính: nhiệt độ/độ ẩm DHT11 (phòng ngủ) to, trạng thái thiết bị. */
void oledDrawHome() {
  display.clearDisplay();

  // Header
  display.fillRect(0, 0, 128, 14, SSD1306_WHITE);
  display.setTextColor(SSD1306_BLACK);
  display.setCursor(4, 3);
  display.print(F("P.NGU"));
  display.setCursor(78, 3);
  display.print(rules.mode == MODE_AUTO ? F("AUTO") : F("MANUAL"));
  display.setTextColor(SSD1306_WHITE);

  // Nhiệt độ / độ ẩm (DHT11)
  display.setCursor(4, 18);
  display.setTextSize(2);
  if (!isnan(lastTemp)) {
    display.printf("%.0f", lastTemp);
    display.setTextSize(1);
    display.print(F("C"));
  } else {
    display.print(F("--"));
    display.setTextSize(1);
  }
  display.setCursor(58, 18);
  display.setTextSize(2);
  if (!isnan(lastHumi)) {
    display.printf("%.0f", lastHumi);
    display.setTextSize(1);
    display.print(F("%"));
  } else {
    display.print(F("--"));
    display.setTextSize(1);
  }

  // Thiết bị: quạt hút, đèn, bơm + cảnh báo
  drawRoundBadge(0, 38, 32, 12, "QUAT", relay1State == "ON");
  drawRoundBadge(34, 38, 26, 12, "DEN", relay2State == "ON");
  drawRoundBadge(62, 38, 26, 12, "BOM", relay3State == "ON");
  const char* alert = !mqReady() ? "NONG" : (isGasAlert ? "GAS!" : (isCo2Alert ? "CO2!" : "OK"));
  drawRoundBadge(90, 38, 36, 12, alert, isGasAlert || isCo2Alert);

  // Footer
  display.setCursor(4, 55);
  display.printf("%s %s Door:%d",
                 WiFi.status() == WL_CONNECTED ? "W" : "-",
                 mqttClient.isConnected() ? "M" : "-",
                 doorAngle);
  display.setCursor(90, 55);
  display.print(isDark ? F("TOI") : F("SANG"));

  if (millis() < faceMsgUntil && lastFaceName[0]) {
    display.fillRect(0, 52, 128, 12, SSD1306_WHITE);
    display.setTextColor(SSD1306_BLACK);
    display.setCursor(4, 54);
    display.printf("Hi %s", lastFaceName);
    display.setTextColor(SSD1306_WHITE);
  }
}

/** Trang 2: giá trị cảm biến và ngưỡng App đã cài. */
void oledDrawRules() {
  display.clearDisplay();
  display.fillRect(0, 0, 128, 14, SSD1306_WHITE);
  display.setTextColor(SSD1306_BLACK);
  display.setCursor(4, 3);
  display.print(rules.mode == MODE_AUTO ? F("CAM BIEN*AUTO") : F("CAM BIEN*MAN"));
  display.setTextColor(SSD1306_WHITE);
  display.setCursor(4, 17);
  display.printf("Gas %4d >%d%s", lastGasRaw, rules.gasThreshold, gasLooksDigital ? " AO?" : "");
  display.setCursor(4, 28);
  display.printf("CO2 %4d >%d", lastCo2Raw, rules.co2Threshold);
  display.setCursor(4, 39);
  display.printf("Dat %4d >%d %s", lastSoilRaw, rules.soilThreshold, isSoilDry ? "KHO" : "AM");
  display.setCursor(4, 50);
  if (!mqReady()) display.printf("MQ dang nong %ds", mqWarmupLeftSec());
  else display.printf("Den:%s Cua giu %ds", rules.darkLightOn ? "TOI" : "OFF", (int)rules.doorHoldSec);
}

void forceOledRulesPage(unsigned long holdMs = 8000) {
  oledPage = 1;
  lastPageFlip = millis();
  showRulesUntil = millis() + holdMs;
}

/** Thanh tiến trình khi đang giữ nút BOOT. */
void oledDrawBootHold() {
  if (bootPressedAt == 0) return;
  unsigned long held = millis() - bootPressedAt;
  if (held < 300) return;
  if (held > BOOT_HOLD_MS) held = BOOT_HOLD_MS;
  display.fillRect(0, 44, 128, 20, SSD1306_BLACK);
  display.drawRect(0, 44, 128, 20, SSD1306_WHITE);
  display.setCursor(4, 46);
  display.print(F("Giu BOOT: cai WiFi"));
  display.fillRect(4, 56, (int)(120UL * held / BOOT_HOLD_MS), 5, SSD1306_WHITE);
}

void oledDraw() {
  if (!oledOk) return;
  if (isFlame) {
    oledDrawFire();
  } else if (portalActive) {
    oledDrawPortal();
  } else {
    if (showRulesUntil != 0 && (long)(millis() - showRulesUntil) < 0) {
      oledPage = 1;
    } else if (millis() - lastPageFlip > 5000) {
      lastPageFlip = millis();
      oledPage = (oledPage + 1) % 2;
      showRulesUntil = 0;
    }
    if (oledPage == 0) oledDrawHome();
    else oledDrawRules();
  }
  oledDrawBootHold();
  display.display();
}

// ─── EEPROM WiFi (giống code cũ) ─────────────────────────────
void saveWifiList() {
  EEPROM.begin(EEPROM_SIZE);
  EEPROM.put(0, wifiCount);
  int addr = sizeof(wifiCount);
  for (int i = 0; i < MAX_WIFI; i++) {
    EEPROM.put(addr, wifiList[i]);
    addr += sizeof(WifiEntry);
  }
  EEPROM.commit();
  EEPROM.end();
}

void loadWifiList() {
  EEPROM.begin(EEPROM_SIZE);
  EEPROM.get(0, wifiCount);
  if (wifiCount < 0 || wifiCount > MAX_WIFI) wifiCount = 0;
  int addr = sizeof(wifiCount);
  for (int i = 0; i < MAX_WIFI; i++) {
    EEPROM.get(addr, wifiList[i]);
    addr += sizeof(WifiEntry);
  }
  EEPROM.end();
}

void addOrUpdateWifi(String ssid, String pass) {
  for (int i = 0; i < wifiCount; i++) {
    if (String(wifiList[i].ssid) == ssid) {
      pass.toCharArray(wifiList[i].pass, 32);
      saveWifiList();
      return;
    }
  }
  if (wifiCount >= MAX_WIFI) {
    for (int i = 0; i < MAX_WIFI - 1; i++) wifiList[i] = wifiList[i + 1];
    wifiCount = MAX_WIFI - 1;
  }
  ssid.toCharArray(wifiList[wifiCount].ssid, 32);
  pass.toCharArray(wifiList[wifiCount].pass, 32);
  wifiCount++;
  saveWifiList();
}

/** Dùng lúc khởi động (giống code cũ): quét, chọn mạng đã lưu mạnh nhất, chờ tối đa 15s. */
bool connectBestWifi() {
  Serial.println(F("\nQuet WiFi..."));
  WiFi.mode(WIFI_STA);
  WiFi.disconnect();
  delay(100);
  if (wifiCount == 0) return false;

  int n = WiFi.scanNetworks();
  int bestIdx = -1, bestRSSI = -999;
  if (n > 0) {
    for (int i = 0; i < n; i++) {
      String scannedSSID = WiFi.SSID(i);
      int rssi = WiFi.RSSI(i);
      for (int w = 0; w < wifiCount; w++) {
        if (String(wifiList[w].ssid) == scannedSSID && rssi > bestRSSI) {
          bestRSSI = rssi;
          bestIdx = w;
        }
      }
    }
    WiFi.scanDelete();
  }
  if (bestIdx < 0) bestIdx = wifiCount - 1;
  wifiTryIdx = bestIdx;

  WiFi.begin(wifiList[bestIdx].ssid, wifiList[bestIdx].pass);
  for (int i = 0; i < 30 && WiFi.status() != WL_CONNECTED; i++) {
    delay(500);
    Serial.print('.');
  }
  if (WiFi.status() == WL_CONNECTED) {
    Serial.println("\nWiFi OK " + WiFi.localIP().toString());
    return true;
  }
  return false;
}

/**
 * Thử vào lại WiFi đã lưu mà KHÔNG đứng chờ, để cảm biến, còi báo cháy và
 * nút BOOT vẫn chạy trong lúc mất mạng. Mỗi lần gọi thử 1 mạng, lần sau thử mạng kế.
 */
void wifiReconnectStep() {
  if (wifiCount == 0) return;
  if (wifiTryIdx >= wifiCount) wifiTryIdx = 0;
  Serial.printf("WiFi thu lai: %s\n", wifiList[wifiTryIdx].ssid);
  WiFi.disconnect();
  WiFi.begin(wifiList[wifiTryIdx].ssid, wifiList[wifiTryIdx].pass);
  wifiTryIdx = (wifiTryIdx + 1) % wifiCount;
}

// ─── AUTO logic ──────────────────────────────────────────────
// Chỉ chạy ở AUTO. MANUAL: không đụng tới thiết bị (riêng báo cháy xử lý trong updateBuzzers).
void applyAutoLogic() {
  if (rules.mode != MODE_AUTO) return;

  // Đèn phòng khách theo LDR → RELAY2
  if (rules.darkLightOn) {
    bool wantLight = isDark;
    if ((relay2State == "ON") != wantLight) {
      setRelay(PIN_RELAY2, wantLight);
      pubRelay2();
    }
  }

  // Quạt hút theo gas MQ5 → RELAY1
  if ((relay1State == "ON") != isGasAlert) {
    setRelay(PIN_RELAY1, isGasAlert);
    pubRelay1();
  }

  // Máy bơm theo độ ẩm đất → RELAY3
  if ((relay3State == "ON") != isSoilDry) {
    setRelay(PIN_RELAY3, isSoilDry);
    pubRelay3();
  }

  // Gas MQ5 vượt ngưỡng → CẢ 2 còi kêu. CO2 MQ135 vượt ngưỡng → còi phòng ngủ kêu.
  // (Có lửa thì 2 còi kêu ở mọi chế độ — xử lý trong updateBuzzers.)
  buzzer1Want = isGasAlert;
  buzzer2Want = isGasAlert || isCo2Alert;
}

// ─── MQTT publish ────────────────────────────────────────────
void mqttPub(const char* device, const String& payload) {
  if (!mqttClient.isConnected()) return;
  mqttClient.publish(String("tele/") + device + "/status", payload, false, 0);
}

String onOff(bool on) { return on ? "{\"value\":\"ON\"}" : "{\"value\":\"OFF\"}"; }

// Gửi "online" dạng retained để ghi đè bản tin Will "offline" (cũng retained),
// nếu không App mở lên sẽ chỉ thấy "offline" còn lưu trên broker.
void pubOnline() {
  if (!mqttClient.isConnected()) return;
  mqttClient.publish(String("tele/") + CHIP_ID + "/status", String("online"), true, 0);
}
void pubTemp(float t) { mqttPub(DEV_TEMP, "{\"value\":" + String(t, 1) + "}"); }
void pubHumi(float h) { mqttPub(DEV_HUMI, "{\"value\":" + String(h, 1) + "}"); }
void pubRelay1() {
  relay1State = relayRead(PIN_RELAY1);
  mqttPub(DEV_RELAY1, "{\"value\":\"" + relay1State + "\"}");
}
void pubRelay2() {
  relay2State = relayRead(PIN_RELAY2);
  mqttPub(DEV_RELAY2, "{\"value\":\"" + relay2State + "\"}");
}
void pubRelay3() {
  relay3State = relayRead(PIN_RELAY3);
  mqttPub(DEV_RELAY3, "{\"value\":\"" + relay3State + "\"}");
}
void pubBuzzers() {
  mqttPub(DEV_BUZZER1, onOff(buzzer1Out));
  mqttPub(DEV_BUZZER2, onOff(buzzer2Out));
}
void pubDoor() { mqttPub(DEV_DOOR, "{\"value\":" + String(doorAngle) + "}"); }
void pubGas() { mqttPub(DEV_GAS, onOff(isGasAlert)); }
void pubCo2() { mqttPub(DEV_CO2, onOff(isCo2Alert)); }
void pubFlame() { mqttPub(DEV_FLAME, onOff(isFlame)); }
void pubSoil() {
  mqttPub(DEV_SOIL, isSoilDry ? "{\"value\":\"DRY\"}" : "{\"value\":\"WET\"}");
}
void pubLdr() {
  mqttPub(DEV_LDR, isDark ? "{\"value\":\"DARK\"}" : "{\"value\":\"LIGHT\"}");
}
void pubFaceEvent(const char* name, const char* action) {
  mqttPub(DEV_FACE, String("{\"name\":\"") + name + "\",\"action\":\"" + action + "\"}");
}
void pubMode() {
  mqttPub(DEV_MODE, rules.mode == MODE_AUTO ? "{\"value\":\"AUTO\"}" : "{\"value\":\"MANUAL\"}");
}
void pubRules() {
  String j = "{";
  j += "\"mode\":\"" + String(rules.mode == MODE_AUTO ? "AUTO" : "MANUAL") + "\",";
  j += "\"darkLightOn\":" + String(rules.darkLightOn ? 1 : 0) + ",";
  j += "\"gasThreshold\":" + String(rules.gasThreshold) + ",";
  j += "\"co2Threshold\":" + String(rules.co2Threshold) + ",";
  j += "\"soilThreshold\":" + String(rules.soilThreshold) + ",";
  j += "\"doorHoldSec\":" + String(rules.doorHoldSec) + ",";
  j += "\"gasScaleMax\":" + String(ADC_MAX);
  j += "}";
  mqttPub(DEV_RULES, j);
}
void pubVitals() {
  String j = "{";
  j += "\"temp\":" + String(isnan(lastTemp) ? 0 : lastTemp, 1) + ",";
  j += "\"humi\":" + String(isnan(lastHumi) ? 0 : lastHumi, 1) + ",";
  j += "\"gas\":" + String(lastGasRaw) + ",";
  j += "\"gasAlert\":" + String(isGasAlert ? 1 : 0) + ",";
  j += "\"gasDigital\":" + String(gasLooksDigital ? 1 : 0) + ",";
  j += "\"co2\":" + String(lastCo2Raw) + ",";
  j += "\"co2Alert\":" + String(isCo2Alert ? 1 : 0) + ",";
  j += "\"soil\":" + String(lastSoilRaw) + ",";
  j += "\"soilDry\":" + String(isSoilDry ? 1 : 0) + ",";
  j += "\"flame\":" + String(isFlame ? 1 : 0) + ",";
  j += "\"dark\":" + String(isDark ? 1 : 0) + ",";
  j += "\"light\":\"" + relay2State + "\",";
  j += "\"fan\":\"" + relay1State + "\",";
  j += "\"pump\":\"" + relay3State + "\",";
  j += "\"buzzerLiving\":\"" + String(buzzer1Out ? "ON" : "OFF") + "\",";
  j += "\"buzzerBedroom\":\"" + String(buzzer2Out ? "ON" : "OFF") + "\",";
  j += "\"door\":" + String(doorAngle) + ",";
  j += "\"mqReady\":" + String(mqReady() ? 1 : 0) + ",";
  j += "\"mode\":\"" + String(rules.mode == MODE_AUTO ? "AUTO" : "MANUAL") + "\"";
  j += "}";
  mqttPub(DEV_VITALS, j);
}

// ─── Đọc JSON đơn giản (giống code cũ) ───────────────────────
String jsonValueToken(const String& s, const char* key) {
  String k = String("\"") + key + "\"";
  int i = s.indexOf(k);
  if (i < 0) return "";
  int c = s.indexOf(':', i + k.length());
  if (c < 0) return "";
  int p = c + 1;
  while (p < (int)s.length() && (s[p] == ' ' || s[p] == '\t' || s[p] == '\n' || s[p] == '\r')) p++;
  int end = p;
  while (end < (int)s.length()) {
    char ch = s[end];
    if (ch == ',' || ch == '}' || ch == ']' || ch == ' ') break;
    end++;
  }
  return s.substring(p, end);
}

int jsonInt(const String& s, const char* key, int defv) {
  String tok = jsonValueToken(s, key);
  if (tok.length() == 0) return defv;
  return tok.toInt();
}

bool jsonHasKey(const String& s, const char* key) {
  String k = String("\"") + key + "\"";
  return s.indexOf(k) >= 0;
}

uint16_t clampAdc(int v) {
  if (v < 0) v = 0;
  if (v > ADC_MAX) v = ADC_MAX;
  return (uint16_t)v;
}

// ─── Xử lý lệnh từ App ───────────────────────────────────────
void handleModePayload(String cmd) {
  cmd.trim();
  cmd.toUpperCase();
  if (cmd.indexOf("AUTO") >= 0) rules.mode = MODE_AUTO;
  else if (cmd.indexOf("MANUAL") >= 0 || cmd.indexOf("MAN") >= 0) rules.mode = MODE_MANUAL;
  else if (cmd == "ON" || cmd == "1") rules.mode = MODE_AUTO;
  else if (cmd == "OFF" || cmd == "0") rules.mode = MODE_MANUAL;
  saveRules();
  pubMode();
  pubRules();
  pubVitals();
  // AUTO: áp dụng ngay; MANUAL: giữ nguyên trạng thái hiện tại, chờ lệnh tay từ App
  if (rules.mode == MODE_AUTO) applyAutoLogic();
  updateBuzzers();
  forceOledRulesPage();
  beep(40);
  Serial.printf("Mode => %s\n", rules.mode == MODE_AUTO ? "AUTO" : "MANUAL");
}

/**
 * JSON ngưỡng từ App (gửi key nào đổi key đó), ví dụ:
 * {"mode":"AUTO","darkLightOn":1,"gasThreshold":500,"co2Threshold":450,
 *  "soilThreshold":600,"doorHoldSec":5}
 * Ngưỡng gas/CO2/đất theo thang 0..1023 (0 = 0V, 1023 = 3.3V ở chân ESP32).
 */
void handleRulesPayload(String cmd) {
  cmd.trim();
  Serial.printf("Rules RX (%u): %s\n", (unsigned)cmd.length(), cmd.c_str());
  if (cmd.length() < 2) return;

  if (!cmd.startsWith("{")) {
    // Không phải JSON: cho phép gửi thẳng AUTO/MANUAL như code cũ
    if (cmd.indexOf("AUTO") >= 0 || cmd.indexOf("MANUAL") >= 0) handleModePayload(cmd);
    else Serial.println(F("Rules: payload khong nhan dien JSON"));
    return;
  }

  if (jsonHasKey(cmd, "mode")) {
    String m = jsonValueToken(cmd, "mode");
    m.replace("\"", "");
    m.toUpperCase();
    if (m.indexOf("AUTO") >= 0) rules.mode = MODE_AUTO;
    else if (m.indexOf("MANUAL") >= 0) rules.mode = MODE_MANUAL;
  }
  if (jsonHasKey(cmd, "darkLightOn")) rules.darkLightOn = jsonInt(cmd, "darkLightOn", rules.darkLightOn) ? 1 : 0;
  if (jsonHasKey(cmd, "gasThreshold"))  rules.gasThreshold  = clampAdc(jsonInt(cmd, "gasThreshold", rules.gasThreshold));
  if (jsonHasKey(cmd, "co2Threshold"))  rules.co2Threshold  = clampAdc(jsonInt(cmd, "co2Threshold", rules.co2Threshold));
  if (jsonHasKey(cmd, "soilThreshold")) rules.soilThreshold = clampAdc(jsonInt(cmd, "soilThreshold", rules.soilThreshold));
  if (jsonHasKey(cmd, "doorHoldSec")) {
    int s = jsonInt(cmd, "doorHoldSec", rules.doorHoldSec);
    if (s < 1) s = 1;
    if (s > 60) s = 60;
    rules.doorHoldSec = (uint8_t)s;
  }

  saveRules();
  pubRules();
  pubMode();
  pubVitals();
  mqttPub(DEV_RULES, "{\"ack\":1}");
  if (rules.mode == MODE_AUTO) applyAutoLogic();
  updateBuzzers();
  forceOledRulesPage(12000);
  beep(30);
  Serial.printf("Rules OK gas=%u co2=%u soil=%u hold=%us mode=%s\n",
                rules.gasThreshold, rules.co2Threshold, rules.soilThreshold,
                (unsigned)rules.doorHoldSec,
                rules.mode == MODE_AUTO ? "AUTO" : "MANUAL");
}

void handleFacePayload(String cmd) {
  cmd.trim();
  String name = "Guest";
  if (cmd.startsWith("{")) {
    int nKey = cmd.indexOf("\"name\"");
    if (nKey >= 0) {
      // Lấy chuỗi giữa 2 dấu ngoặc kép ngay sau dấu ':' của "name"
      int colon = cmd.indexOf(':', nKey + 6);
      int q1 = (colon >= 0) ? cmd.indexOf('"', colon + 1) : -1;
      int q2 = (q1 >= 0) ? cmd.indexOf('"', q1 + 1) : -1;
      if (q1 >= 0 && q2 > q1 + 1) name = cmd.substring(q1 + 1, q2);
    }
    String up = cmd; up.toUpperCase();
    if (up.indexOf("\"CLOSE\"") >= 0 || up.indexOf("\"OFF\"") >= 0) {
      closeDoorNow(); pubDoor(); pubFaceEvent(name.c_str(), "CLOSE"); return;
    }
  } else {
    String up = cmd; up.toUpperCase();
    if (up == "OFF" || up == "CLOSE" || up == "0") {
      closeDoorNow(); pubDoor(); pubFaceEvent("System", "CLOSE"); return;
    }
    if (up != "ON" && up != "OPEN" && up != "1" && cmd.length() > 0) name = cmd;
  }
  beep(60);
  openDoorForAccess(name.c_str());
  pubDoor();
  pubFaceEvent(name.c_str(), "OPEN");
}

/** Cửa chính: OPEN/CLOSE hoặc gửi số góc 0..180 (chỉnh góc tay, không tự đóng). */
void handleDoorPayload(String cmd) {
  cmd.trim();
  String up = cmd; up.toUpperCase();
  if (up == "ON" || up == "OPEN") { openDoorForAccess("Remote"); pubDoor(); return; }
  if (up == "OFF" || up == "CLOSE") { closeDoorNow(); pubDoor(); return; }
  if (cmd.length() && (isDigit(cmd.charAt(0)) || cmd.charAt(0) == '-')) {
    doorAutoClose = false;
    adjustDoorAngle(cmd.toInt());
    pubDoor();
  }
}

/** Bật/tắt tay 1 relay — chỉ nhận ở MANUAL (giống code cũ). */
void handleManualRelay(uint8_t pin, const String& cmd) {
  if (rules.mode != MODE_MANUAL) {
    Serial.println(F("Bo qua relay: dang AUTO"));
    return;
  }
  String up = cmd; up.toUpperCase();
  setRelay(pin, up == "ON");
  if (pin == PIN_RELAY1) pubRelay1();
  else if (pin == PIN_RELAY2) pubRelay2();
  else pubRelay3();
  pubVitals();
}

/** Bật/tắt tay còi — chỉ nhận ở MANUAL. Khi có lửa, còi vẫn kêu dù App tắt. */
void handleManualBuzzer(bool* want, const String& cmd) {
  if (rules.mode != MODE_MANUAL) {
    Serial.println(F("Bo qua coi: dang AUTO"));
    return;
  }
  String up = cmd; up.toUpperCase();
  *want = (up == "ON");
  updateBuzzers();
  pubBuzzers();
  pubVitals();
}

void mqttCallback(const String& topicStr, const String& payload) {
  String topic = topicStr;
  String cmd = payload;
  cmd.trim();
  Serial.printf("MQTT %s <= %s\n", topic.c_str(), cmd.c_str());

  if (topic.indexOf(DEV_MODE) >= 0) {
    handleModePayload(cmd);
  } else if (topic.indexOf(DEV_RULES) >= 0) {
    if (topic.indexOf("/GET") >= 0 || cmd.equalsIgnoreCase("GET") || cmd.equalsIgnoreCase("STATUS")) {
      pubRules();
      pubMode();
      forceOledRulesPage(8000);
    } else {
      handleRulesPayload(cmd);
    }
  } else if (topic.indexOf(DEV_FACE) >= 0) {
    handleFacePayload(cmd);
  } else if (topic.indexOf(DEV_DOOR) >= 0) {
    handleDoorPayload(cmd);
  } else if (topic.indexOf(DEV_RELAY1) >= 0) {
    handleManualRelay(PIN_RELAY1, cmd);
  } else if (topic.indexOf(DEV_RELAY2) >= 0) {
    handleManualRelay(PIN_RELAY2, cmd);
  } else if (topic.indexOf(DEV_RELAY3) >= 0) {
    handleManualRelay(PIN_RELAY3, cmd);
  } else if (topic.indexOf(DEV_BUZZER1) >= 0) {
    handleManualBuzzer(&buzzer1Want, cmd);
  } else if (topic.indexOf(DEV_BUZZER2) >= 0) {
    handleManualBuzzer(&buzzer2Want, cmd);
  }
}

void reconnectMQTT() {
  if (mqttClient.isConnected()) return;
  Serial.printf("MQTT WSS ... ");
  uint64_t mac = ESP.getEfuseMac();
  String clientId = "ESP32-" + String((uint32_t)(mac >> 16), HEX);
  mqttClient.setWill(String("tele/") + CHIP_ID + "/status", "offline", true, 1);
  if (!mqttClient.connect(clientId, "", "")) {
    Serial.println(F("fail"));
    return;
  }
  Serial.println(F("OK"));
  pubOnline();
  wsClient.loop(); delay(30);

  auto sub = [](const String& topic) {
    mqttClient.subscribe(topic, [topic](const char* p, unsigned int n) {
      String cmd; for (unsigned int i = 0; i < n; i++) cmd += p[i];
      mqttCallback(topic, cmd);
    });
    wsClient.loop(); delay(30);
  };

  sub(String("cmnd/") + DEV_RELAY1 + "/POWER");
  sub(String("cmnd/") + DEV_RELAY2 + "/POWER");
  sub(String("cmnd/") + DEV_RELAY3 + "/POWER");
  sub(String("cmnd/") + DEV_BUZZER1 + "/POWER");
  sub(String("cmnd/") + DEV_BUZZER2 + "/POWER");
  sub(String("cmnd/") + DEV_DOOR + "/POWER");
  sub(String("cmnd/") + DEV_FACE + "/POWER");
  sub(String("cmnd/") + DEV_MODE + "/POWER");
  sub(String("cmnd/") + DEV_RULES + "/SET");
  sub(String("cmnd/") + DEV_RULES + "/POWER");
  sub(String("cmnd/") + DEV_RULES + "/GET");

  // Đồng bộ App ngay khi online
  forceOledRulesPage(10000);
  pubRelay1(); wsClient.loop(); delay(20);
  pubRelay2();
  pubRelay3(); wsClient.loop(); delay(20);
  pubBuzzers();
  pubDoor();
  pubGas();
  pubCo2();
  pubFlame();
  pubSoil();
  pubLdr(); wsClient.loop(); delay(20);
  pubMode();
  pubRules();
  pubVitals();
}

// ─── Portal cấu hình WiFi (giống code cũ) ────────────────────
const char PORTAL_HTML[] PROGMEM = R"rawhtml(
<!DOCTYPE html><html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NhaKinh</title>
<style>body{font-family:sans-serif;background:#0a0e1a;color:#e2e8f0;display:flex;justify-content:center;padding:20px}
.c{max-width:400px;width:100%}input{width:100%;padding:10px;margin-bottom:10px;border-radius:5px;border:none;box-sizing:border-box}
button{padding:10px;width:100%;background:#0ea5e9;color:#fff;border:none;border-radius:5px;font-weight:bold}</style>
</head><body><div class="c"><h2>NhaKinh WiFi</h2>
<button onclick="scan()" style="margin-bottom:10px;background:#6366f1">Quet mang</button>
<div id="w"></div>
<input id="s" placeholder="Ten WiFi"><input type="password" id="p" placeholder="Mat khau">
<button onclick="conn()">Ket noi</button><div id="st"></div></div>
<script>
function scan(){document.getElementById('w').innerHTML='Dang quet...';fetch('/scan').then(r=>r.json()).then(l=>{
document.getElementById('w').innerHTML=l.map(n=>`<div style="padding:6px;background:#1e293b;margin:4px 0;border-radius:6px" onclick="document.getElementById('s').value='${n.ssid}'">${n.ssid} (${n.rssi})</div>`).join('')
}).catch(()=>document.getElementById('w').innerHTML='Loi')}
function conn(){const s=document.getElementById('s').value,p=document.getElementById('p').value;if(!s)return alert('Nhap WiFi');
const st=document.getElementById('st');st.innerHTML='Dang ket noi...';
fetch('/connect',{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:'ssid='+encodeURIComponent(s)+'&pass='+encodeURIComponent(p)})
.then(r=>r.json()).then(d=>{st.innerHTML=d.ok?'OK restart...':'Loi: '+(d.message||'')})}
</script></body></html>
)rawhtml";

void handleNotFound() {
  webServer.sendHeader("Location", "http://192.168.4.1/", true);
  webServer.send(302, "text/plain", "");
}
void handleRoot() { webServer.send_P(200, "text/html", PORTAL_HTML); }
void handleScan() {
  int n = WiFi.scanNetworks();
  String json = "[";
  for (int i = 0; i < n; i++) {
    if (i) json += ',';
    json += "{\"ssid\":\"" + WiFi.SSID(i) + "\",\"rssi\":" + String(WiFi.RSSI(i)) + "}";
  }
  json += "]";
  WiFi.scanDelete();
  webServer.send(200, "application/json", json);
}
void handleConnect() {
  String ssid = webServer.arg("ssid");
  String pass = webServer.arg("pass");
  if (!ssid.length()) {
    webServer.send(200, "application/json", "{\"ok\":false,\"message\":\"empty\"}");
    return;
  }
  WiFi.begin(ssid.c_str(), pass.c_str());
  for (int i = 0; i < 30 && WiFi.status() != WL_CONNECTED; i++) delay(500);
  if (WiFi.status() == WL_CONNECTED) {
    addOrUpdateWifi(ssid, pass);
    webServer.send(200, "application/json", "{\"ok\":true}");
    delay(800);
    ESP.restart();
  } else {
    WiFi.disconnect();
    webServer.send(200, "application/json", "{\"ok\":false,\"message\":\"fail\"}");
  }
}
void startPortal() {
  portalActive = true;
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAPConfig(apIP, apIP, IPAddress(255, 255, 255, 0));
  WiFi.softAP(AP_SSID, AP_PASSWORD);
  dnsServer.start(DNS_PORT, "*", apIP);
  webServer.on("/", HTTP_GET, handleRoot);
  webServer.on("/scan", HTTP_GET, handleScan);
  webServer.on("/connect", HTTP_POST, handleConnect);
  webServer.onNotFound(handleNotFound);
  webServer.begin();
  oledDraw();
}

/**
 * Nút BOOT (GPIO0, nhấn = LOW) — thay cho "reset 2 lần" của code cũ.
 * Giữ liên tục 5 giây → xoá danh sách WiFi đã lưu (giống double reset cũ)
 * rồi phát WiFi cấu hình. Thả nút trước 5 giây thì không làm gì.
 */
void checkBootButton(unsigned long now) {
  static bool handled = false;
  if (digitalRead(PIN_BOOT) == LOW) {
    if (bootPressedAt == 0) {
      bootPressedAt = now ? now : 1;
      handled = false;
    } else if (!handled && now - bootPressedAt >= BOOT_HOLD_MS) {
      handled = true;
      if (!portalActive) {
        Serial.println(F("BOOT 5s -> xoa WiFi, bat portal"));
        beep(300);
        wifiCount = 0;
        saveWifiList();
        startPortal();
      }
    }
  } else {
    bootPressedAt = 0;
    handled = false;
  }
}

void setup() {
  // Đặt mức TẮT (HIGH) trước rồi mới bật OUTPUT để còi không kêu lúc khởi động
  digitalWrite(PIN_BUZZER1, BUZZER_OFF); pinMode(PIN_BUZZER1, OUTPUT); digitalWrite(PIN_BUZZER1, BUZZER_OFF);
  digitalWrite(PIN_BUZZER2, BUZZER_OFF); pinMode(PIN_BUZZER2, OUTPUT); digitalWrite(PIN_BUZZER2, BUZZER_OFF);

  Serial.begin(115200);
  delay(200);
  Serial.println(F("\n=== NhaKinh ESP32 v2 AUTO/MANUAL ==="));
  Serial.printf("OLED %d/%d | DHT=%d | MQ5=%d MQ135=%d Soil=%d | Flame=%d LDR=%d\n",
                PIN_OLED_SDA, PIN_OLED_SCL, PIN_DHT, PIN_GAS, PIN_CO2, PIN_SOIL,
                PIN_FLAME, PIN_LDR);
  Serial.printf("Coi khach=%d ngu=%d | QuatHut=%d Den=%d Bom=%d | Servo=%d\n",
                PIN_BUZZER1, PIN_BUZZER2, PIN_RELAY1, PIN_RELAY2, PIN_RELAY3, PIN_DOOR);

  analogReadResolution(12);  // ESP32 ADC 12-bit; readMqScaled() map về 0..1023

  pinMode(PIN_RELAY1, OUTPUT); setRelay(PIN_RELAY1, false);
  pinMode(PIN_RELAY2, OUTPUT); setRelay(PIN_RELAY2, false);
  pinMode(PIN_RELAY3, OUTPUT); setRelay(PIN_RELAY3, false);
  pinMode(PIN_LDR, INPUT_PULLUP);
  pinMode(PIN_FLAME, INPUT_PULLUP);
  pinMode(PIN_BOOT, INPUT_PULLUP);

  dht.begin();
  loadRules();
  oledInit();

  // Test 2 còi lúc boot (giống code cũ: 2 tiếng ngắn)
  beep(120);
  delay(80);
  digitalWrite(PIN_BUZZER2, BUZZER_ON); delay(120); digitalWrite(PIN_BUZZER2, BUZZER_OFF);

  ESP32PWM::allocateTimer(0);
  ESP32PWM::allocateTimer(1);
  servoDoor.setPeriodHertz(50);
  servoDoor.attach(PIN_DOOR, 500, 2400);
  delay(40);
  closeDoorNow();

  wsClient.beginSSL(MQTT_HOST, MQTT_PORT, MQTT_PATH);
  wsClient.setExtraHeaders("Sec-WebSocket-Protocol: mqtt");
  mqttClient.begin(wsClient);

  // WiFi: chưa lưu mạng nào → phát WiFi cấu hình ngay.
  // Có mạng đã lưu → thử kết nối; không được thì loop() thử tiếp, đủ 30s mới phát WiFi.
  loadWifiList();
  if (wifiCount == 0) {
    startPortal();
  } else {
    wifiLostSince = millis();          // bắt đầu tính 30 giây từ lúc thử lần đầu
    if (connectBestWifi()) wifiLostSince = 0;
    lastReconnect = millis();
    oledDraw();
  }
}

void loop() {
  unsigned long now = millis();

  // ── 1. Nút BOOT ──
  checkBootButton(now);

  // ── 2. Mạng ──
  if (portalActive) {
    dnsServer.processNextRequest();
    webServer.handleClient();
  } else if (WiFi.status() != WL_CONNECTED) {
    // Mất WiFi / không tìm thấy / không vào được: thử lại mỗi 10s,
    // tính từ lúc mất mạng đủ 30s vẫn không được → phát WiFi "NhaKinh".
    if (wifiLostSince == 0) {
      wifiLostSince = now;
      Serial.println(F("Mat WiFi, thu ket noi lai trong 30s"));
    }
    if (now - wifiLostSince >= WIFI_FAIL_PORTAL_MS) {
      Serial.println(F("30s khong vao duoc WiFi -> phat WiFi NhaKinh"));
      startPortal();
    } else if (now - lastReconnect >= RECONNECT_MS) {
      lastReconnect = now;
      wifiReconnectStep();
    }
  } else {
    wifiLostSince = 0;
    wsClient.loop();
    mqttClient.update();
    if (!mqttClient.isConnected() && now - lastReconnect >= 5000) {
      lastReconnect = now;
      reconnectMQTT();
    }
    if (now - lastHeartbeat >= HEARTBEAT_MS) {
      lastHeartbeat = now;
      pubOnline();
      pubMode();
    }
  }

  // ── 3. Cảm biến lửa (đọc mỗi vòng loop, phản ứng nhanh nhất) ──
  bool flameNow = (digitalRead(PIN_FLAME) == FLAME_ACTIVE);
  if (flameNow) lastFlameSeen = now;
  bool flame = flameNow || (isFlame && now - lastFlameSeen < FLAME_HOLD_MS);
  if (flame != isFlame) {
    isFlame = flame;
    updateBuzzers();
    pubFlame();
    pubVitals();
    Serial.printf("LUA=%d\n", isFlame);
  }

  // ── 4. Cửa tự đóng sau khi mở bằng lệnh OPEN ──
  if (doorAutoClose && (long)(now - doorCloseAt) >= 0) {
    closeDoorNow();
    pubDoor();
  }

  // ── 5. Gas MQ5, CO2 MQ135, độ ẩm đất, LDR + AUTO ──
  if (now - lastFastRead >= SENSOR_FAST_MS) {
    lastFastRead = now;

    static bool mqReadyLogged = false;
    if (!mqReadyLogged && mqReady()) {
      mqReadyLogged = true;
      Serial.println(F("MQ5/MQ135 da lam nong xong, bat dau bao gas/CO2"));
      pubVitals();
    }

    lastGasRaw = readMqScaled(PIN_GAS, &gasLooksDigital);
    // Đang làm nóng MQ → chưa tin giá trị, không báo động
    bool gas = mqReady() && thresholdWithHyst(isGasAlert, lastGasRaw, rules.gasThreshold, GAS_HYST);
    if (gas != isGasAlert) {
      isGasAlert = gas;
      pubGas();
      pubVitals();
      Serial.printf("GAS=%d adc=%d thr=%d\n", isGasAlert, lastGasRaw, rules.gasThreshold);
    }

    lastCo2Raw = readMqScaled(PIN_CO2, nullptr);
    bool co2 = mqReady() && thresholdWithHyst(isCo2Alert, lastCo2Raw, rules.co2Threshold, CO2_HYST);
    if (co2 != isCo2Alert) {
      isCo2Alert = co2;
      pubCo2();
      pubVitals();
      Serial.printf("CO2=%d adc=%d thr=%d\n", isCo2Alert, lastCo2Raw, rules.co2Threshold);
    }

    // Độ ẩm đất analog: >= ngưỡng App → đất khô (có vùng trễ SOIL_HYST)
    int soil = readMqScaled(PIN_SOIL, nullptr);   // cùng cách đọc ADC 0..1023
    if (SOIL_INVERT) soil = ADC_MAX - soil;      // quy về: số càng lớn = càng khô
    lastSoilRaw = soil;
    bool dry = thresholdWithHyst(isSoilDry, lastSoilRaw, rules.soilThreshold, SOIL_HYST);
    if (dry != isSoilDry) {
      isSoilDry = dry;
      pubSoil();
      pubVitals();
      Serial.printf("DAT KHO=%d adc=%d thr=%d\n", isSoilDry, lastSoilRaw, rules.soilThreshold);
    }

    bool dark = (digitalRead(PIN_LDR) == LDR_DARK);
    if (dark != isDark) {
      isDark = dark;
      pubLdr();
    }

    static unsigned long lastLog = 0;
    if (millis() - lastLog > 2000) {
      lastLog = millis();
      Serial.printf("Gas=%d CO2=%d Dat=%d Lua=%d Toi=%d\n",
                    lastGasRaw, lastCo2Raw, lastSoilRaw, isFlame, isDark);
    }

    applyAutoLogic();
    updateBuzzers();
  }

  // ── 6. DHT11 phòng ngủ ──
  if (now - lastTelemetry >= TELEMETRY_MS) {
    lastTelemetry = now;
    float h = dht.readHumidity();
    float t = dht.readTemperature();
    if (!isnan(t) && !isnan(h)) {
      lastTemp = t;
      lastHumi = h;
      pubTemp(t);
      pubHumi(h);
      pubVitals();
    }
  }

  // ── 7. OLED ──
  if (now - lastOled >= OLED_MS) {
    lastOled = now;
    oledDraw();
  }
}

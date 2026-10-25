/*
 * =========================================================
 *  TEST CÒI + CẢM BIẾN MQ9  (dự án Xe An Toàn - bước 1)
 * =========================================================
 *  Nối dây:
 *    MQ9 VCC -> VIN (5V)      MQ9 GND -> GND
 *    MQ9 AO  -> [10k] -> GPIO34 -> [20k] -> GND   (cầu chia áp)
 *    MQ9 DO  -> GPIO35  (không bắt buộc, chỉ hiển thị)
 *    Còi     -> GPIO25  (module 3 chân: I/O; còi 2 chân: qua transistor)
 *
 *  Mở Serial Monitor 115200. Gõ lệnh rồi Enter:
 *    b = thử còi lại    p = đổi kiểu còi chủ động / thụ động
 *    r = đo lại mức nền  (ở nơi không khí sạch)
 */
#include <Arduino.h>
#include <esp_arduino_version.h>

// ---------- Cấu hình ----------
#define PIN_BUZZER   25
#define PIN_MQ9_AO   34
#define PIN_MQ9_DO   35
#define DIVIDER      1.5f   // 10k + 20k -> 1.5 ; hai điện trở bằng nhau -> 2.0 ; nối thẳng -> 1.0
#define WARMUP_SEC   60     // thời gian làm nóng MQ9
#define ALARM_RISE_V 0.40f  // điện áp tăng hơn mức nền bấy nhiêu volt thì báo động
#define BUZZER_ACTIVE_LEVEL HIGH   // module còi kích mức thấp thì đổi thành LOW

bool passive = false;       // false = còi chủ động (tự kêu khi cấp điện)
float baseline = -1;        // điện áp nền trong không khí sạch
float vFilt = -1;
uint32_t bootMs;

// ---------- Còi ----------
// Phát âm cho còi thụ động bằng PWM (chạy được trên cả core ESP32 2.x và 3.x)
bool pwmAttached = false;
void toneStart(int freq) {
#if ESP_ARDUINO_VERSION_MAJOR >= 3
  if (!pwmAttached) ledcAttach(PIN_BUZZER, freq, 10);
  ledcWriteTone(PIN_BUZZER, freq);
#else
  if (!pwmAttached) { ledcSetup(0, freq, 10); ledcAttachPin(PIN_BUZZER, 0); }
  ledcWriteTone(0, freq);
#endif
  pwmAttached = true;
}
void toneStop() {
  if (pwmAttached) {
#if ESP_ARDUINO_VERSION_MAJOR >= 3
    ledcDetach(PIN_BUZZER);
#else
    ledcDetachPin(PIN_BUZZER);
#endif
    pwmAttached = false;
    pinMode(PIN_BUZZER, OUTPUT);
  }
  digitalWrite(PIN_BUZZER, !BUZZER_ACTIVE_LEVEL);
}

void buzzerOn() {
  if (passive) toneStart(2700);
  else digitalWrite(PIN_BUZZER, BUZZER_ACTIVE_LEVEL);
}
void buzzerOff() { toneStop(); }
void beep(int n, int onMs = 120, int offMs = 120) {
  for (int i = 0; i < n; i++) { buzzerOn(); delay(onMs); buzzerOff(); delay(offMs); }
}

void buzzerTest() {
  Serial.println("\n[COI] --- Buoc 1: kieu CHU DONG (active), keu 3 tieng ---");
  passive = false; beep(3, 300, 300);
  delay(700);
  Serial.println("[COI] --- Buoc 2: kieu THU DONG (passive), phat 3 not nhac ---");
  passive = true;
  int notes[] = {1500, 2700, 4000};
  for (int f : notes) { toneStart(f); delay(300); toneStop(); delay(200); }
  passive = false;
  Serial.println("[COI] Buoc 1 keu to, ro    -> coi CHU DONG (mac dinh, khong can doi gi)");
  Serial.println("[COI] Chi buoc 2 keu ro    -> coi THU DONG: go 'p' de doi");
  Serial.println("[COI] Ca hai deu im lang  -> kiem tra day noi / nguon cho coi\n");
}

// ---------- MQ9 ----------
float readVolt(int &rawOut) {
  uint32_t sumMv = 0, sumRaw = 0;
  for (int i = 0; i < 32; i++) { sumMv += analogReadMilliVolts(PIN_MQ9_AO); sumRaw += analogRead(PIN_MQ9_AO); }
  rawOut = sumRaw / 32;
  return (sumMv / 32.0f) / 1000.0f;   // điện áp tại chân GPIO34
}

void measureBaseline() {
  Serial.println("[MQ9] Dang do muc nen (10 giay)...");
  float s = 0; int raw;
  for (int i = 0; i < 100; i++) { s += readVolt(raw) * DIVIDER; delay(100); }   // 10 giây
  baseline = s / 100;
  Serial.printf("[MQ9] Muc nen = %.2f V. Bao dong khi > %.2f V\n", baseline, baseline + ALARM_RISE_V);
  beep(2, 80, 80);
}

void setup() {
  Serial.begin(115200);
  delay(500);
  pinMode(PIN_BUZZER, OUTPUT);
  digitalWrite(PIN_BUZZER, !BUZZER_ACTIVE_LEVEL);
  pinMode(PIN_MQ9_DO, INPUT);
  analogReadResolution(12);
  analogSetPinAttenuation(PIN_MQ9_AO, ADC_11db);

  Serial.println("\n===== TEST COI + MQ9 =====");
  buzzerTest();
  Serial.printf("[MQ9] Lam nong %d giay. So lieu se tang roi giam dan, la binh thuong.\n", WARMUP_SEC);
  bootMs = millis();
}

void loop() {
  // Lệnh từ Serial Monitor
  if (Serial.available()) {
    char c = Serial.read();
    if (c == 'b') buzzerTest();
    if (c == 'p') { passive = !passive; Serial.printf("[COI] Kieu coi: %s\n", passive ? "THU DONG" : "CHU DONG"); beep(2); }
    if (c == 'r') measureBaseline();
  }

  static uint32_t last = 0;
  if (millis() - last < 500) return;
  last = millis();

  int raw;
  float vPin = readVolt(raw);
  float vSensor = vPin * DIVIDER;
  vFilt = vFilt < 0 ? vSensor : vFilt * 0.7f + vSensor * 0.3f;
  bool doHigh = digitalRead(PIN_MQ9_DO) == HIGH;  // chỉ hiển thị: mức logic DO tùy loại module

  // Theo dõi độ dao động trong 10 giây (không khí sạch, đứng yên thì nên < 0.3V)
  static float wMin = 99, wMax = 0; static uint32_t wStart = millis();
  wMin = min(wMin, vSensor); wMax = max(wMax, vSensor);
  if (millis() - wStart >= 10000) {
    float sw = wMax - wMin;
    Serial.printf("----- 10s qua: MQ9 thap nhat %.2fV, cao nhat %.2fV, dao dong %.2fV -> %s -----\n",
                  wMin, wMax, sw, sw < 0.3f ? "ON DINH" : "CHUA ON DINH (gio/quat? cam bien moi?)");
    wMin = 99; wMax = 0; wStart = millis();
  }

  uint32_t elapsed = (millis() - bootMs) / 1000;
  bool warming = elapsed < WARMUP_SEC;

  // Thanh hiển thị trực quan 0..5V
  char bar[26]; int n = constrain((int)(vFilt / 5.0f * 25), 0, 25);
  for (int i = 0; i < 25; i++) bar[i] = i < n ? '#' : '.';
  bar[25] = 0;

  Serial.printf("ADC=%4d  chan34=%.2fV  MQ9=%.2fV [%s]  DO=%s", raw, vPin, vFilt, bar, doHigh ? "CAO" : "thap");

  if (vPin > 3.05f) Serial.print("  !!QUA 3V - kiem tra cau chia ap!!");
  if (raw < 20 && !warming) Serial.print("  (gan 0V - kiem tra day AO/nguon 5V)");

  if (warming) {
    Serial.printf("  | lam nong con %lus\n", (unsigned long)(WARMUP_SEC - elapsed));
    return;
  }
  if (baseline < 0) measureBaseline();

  bool alarm = vFilt > baseline + ALARM_RISE_V;
  Serial.printf("  | %s\n", alarm ? ">>> PHAT HIEN KHI! <<<" : "an toan");
  if (alarm) beep(vFilt > baseline + 2 * ALARM_RISE_V ? 4 : 2, 80, 60);
}

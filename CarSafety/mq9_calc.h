#pragma once
// Tính toán của MQ9: logic thuần, không phụ thuộc Arduino. Công thức Rs, ppm, trung vị,
// vùng điện áp hỏng và bộ hiệu chuẩn chạy theo bước (không chặn vòng lặp chính).
#include <stdint.h>

float mq9VoltToRs(float volt);                         // kOhm, kẹp để không chia cho 0
float mq9RatioToPpm(float ratio, float a, float b);    // ppm = a * ratio^b, kẹp trong [0, MQ9_PPM_MAX]
float mq9Median(const float* values, uint8_t n);       // không sửa mảng vào, dùng tối đa MQ9_MEDIAN_N phần tử
bool  mq9VoltFaulty(float volt);                       // điện áp nằm trong vùng cảm biến hỏng

// Phần lưu vào flash
struct Mq9CalStore {
  float r0;        // kOhm, 0 = chưa có
  bool  userDone;  // người đã chủ động hiệu chuẩn (tự hiệu chuẩn tạm không tính)
};

enum Mq9CalResult { MQ9_CAL_RUNNING, MQ9_CAL_OK, MQ9_CAL_FAILED };

struct Mq9Calibration {
  bool     active;        // đang đo
  bool     byUser;        // lượt đo do người chủ động
  bool     bad;           // có mẫu nằm trong vùng hỏng
  uint8_t  count;
  float    sumRs;
  uint32_t lastSampleMs;
  bool     failed;        // lượt gần nhất lỗi: tự hiệu chuẩn phải chờ MQ9_AUTO_CAL_RETRY_MS
  uint32_t failedAtMs;
};

// Trả false nếu đang có lượt đo khác
bool mq9CalStart(Mq9Calibration& c, bool byUser, uint32_t nowMs);
// Đã tới lúc lấy mẫu kế tiếp
bool mq9CalDue(const Mq9Calibration& c, uint32_t nowMs);
// Nạp một mẫu. Lượt đo kết thúc khi trả OK (store đã cập nhật) hoặc FAILED (store giữ nguyên).
Mq9CalResult mq9CalSample(Mq9Calibration& c, float volt, uint32_t nowMs, Mq9CalStore& store);
// Chưa có R0 và đã làm nóng: tới lúc tự hiệu chuẩn tạm
bool mq9AutoCalDue(const Mq9Calibration& c, float r0, bool warmedUp, uint32_t nowMs);

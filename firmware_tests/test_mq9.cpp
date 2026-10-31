// Test công thức MQ9 với giá trị tính sẵn từ các hằng trong config.h.
#include <math.h>
#include "check.h"
#include "config.h"
#include "mq9_calc.h"

namespace {

bool near(float actual, float expected, float tol) { return fabsf(actual - expected) <= tol; }

void testVoltToRs() {
  // Rs = RL * (Vc - V) / V với RL = 10k, Vc = 5 V
  CHECK(near(mq9VoltToRs(1.0f), 40.0f, 0.001f));
  CHECK(near(mq9VoltToRs(2.5f), 10.0f, 0.001f));
  CHECK(near(mq9VoltToRs(4.0f), 2.5f, 0.001f));
}

void testVoltToRsClampsAtTheEnds() {
  CHECK(near(mq9VoltToRs(0.0f), 4990.0f, 0.01f));     // không chia cho 0
  CHECK(near(mq9VoltToRs(-1.0f), 4990.0f, 0.01f));
  CHECK(near(mq9VoltToRs(5.0f), 0.02004f, 0.0001f));  // không ra Rs âm hoặc bằng 0
  CHECK(near(mq9VoltToRs(6.0f), 0.02004f, 0.0001f));
}

void testPpmCurves() {
  CHECK(near(mq9RatioToPpm(1.0f, CO_A, CO_B), 599.65f, 0.01f));
  CHECK(near(mq9RatioToPpm(2.0f, CO_A, CO_B), 126.586f, 0.01f));
  CHECK(near(mq9RatioToPpm(9.6f, CO_A, CO_B), 3.747f, 0.01f));
  CHECK(near(mq9RatioToPpm(2.0f, LPG_A, LPG_B), 219.87f, 0.01f));
  CHECK(near(mq9RatioToPpm(2.0f, CH4_A, CH4_B), 681.177f, 0.05f));
}

void testPpmSaturates() {
  CHECK(near(mq9RatioToPpm(0.001f, CH4_A, CH4_B), MQ9_PPM_MAX, 0.5f));
  CHECK(near(mq9RatioToPpm(0.0f, CO_A, CO_B), MQ9_PPM_MAX, 0.5f));
  CHECK(near(mq9RatioToPpm(-1.0f, CO_A, CO_B), MQ9_PPM_MAX, 0.5f));
  CHECK(near(mq9RatioToPpm(NAN, CO_A, CO_B), MQ9_PPM_MAX, 0.5f));   // không để NaN lọt vào engine
}

void testMedianDropsSpikes() {
  const float spikeHigh[] = {1.0f, 1.1f, 4.9f, 0.9f, 1.05f};
  CHECK(near(mq9Median(spikeHigh, 5), 1.05f, 0.0001f));
  const float spikeLow[] = {2.0f, 0.0f, 2.1f, 2.2f, 1.9f};
  CHECK(near(mq9Median(spikeLow, 5), 2.0f, 0.0001f));
  const float twoSpikes[] = {4.9f, 1.0f, 1.0f, 4.9f, 1.0f};
  CHECK(near(mq9Median(twoSpikes, 5), 1.0f, 0.0001f));
}

void testMedianPartiallyFilled() {
  const float one[] = {3.3f};
  CHECK(near(mq9Median(one, 1), 3.3f, 0.0001f));
  const float two[] = {2.0f, 1.0f};
  CHECK(near(mq9Median(two, 2), 2.0f, 0.0001f));    // như bản cũ: lấy phần tử n/2 sau khi xếp
  CHECK(near(mq9Median(nullptr, 0), 0.0f, 0.0001f));
}

void testMedianLeavesInputAndIgnoresExcess() {
  const float values[] = {5.0f, 1.0f, 3.0f, 2.0f, 4.0f, 9.0f, 9.0f, 9.0f};
  CHECK(near(mq9Median(values, 5), 3.0f, 0.0001f));
  CHECK(near(values[0], 5.0f, 0.0001f));            // không xếp lại mảng lịch sử vòng
  CHECK(near(mq9Median(values, 8), 3.0f, 0.0001f)); // chỉ dùng MQ9_MEDIAN_N phần tử đầu
}

void testFaultRange() {
  CHECK(mq9VoltFaulty(0.0f));
  CHECK(mq9VoltFaulty(0.02f));
  CHECK(mq9VoltFaulty(0.049f));
  CHECK(!mq9VoltFaulty(0.05f));
  CHECK(!mq9VoltFaulty(2.5f));
  CHECK(!mq9VoltFaulty(4.59f));
  CHECK(mq9VoltFaulty(4.6f));
  CHECK(mq9VoltFaulty(5.0f));
}

}  // namespace

int main() {
  testVoltToRs();
  testVoltToRsClampsAtTheEnds();
  testPpmCurves();
  testPpmSaturates();
  testMedianDropsSpikes();
  testMedianPartiallyFilled();
  testMedianLeavesInputAndIgnoresExcess();
  testFaultRange();
  return CHECK_DONE("test_mq9");
}

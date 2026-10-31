#pragma once
// Khung test nhỏ, không phụ thuộc thư viện ngoài. Kiểm hỏng không dừng chương trình;
// CHECK_DONE trả mã thoát khác 0 nếu có kiểm hỏng.
#include <cstdio>

inline int checkFailures = 0;
inline int checkTotal = 0;

#define CHECK(cond)                                                       \
  do {                                                                    \
    checkTotal++;                                                         \
    if (!(cond)) {                                                        \
      checkFailures++;                                                    \
      std::printf("HONG %s:%d: %s\n", __FILE__, __LINE__, #cond);         \
    }                                                                     \
  } while (0)

#define CHECK_EQ(actual, expected)                                        \
  do {                                                                    \
    checkTotal++;                                                         \
    long long a_ = (long long)(actual), b_ = (long long)(expected);       \
    if (a_ != b_) {                                                       \
      checkFailures++;                                                    \
      std::printf("HONG %s:%d: %s = %lld, mong doi %lld\n", __FILE__,     \
                  __LINE__, #actual, a_, b_);                             \
    }                                                                     \
  } while (0)

#define CHECK_DONE(name)                                                  \
  (std::printf("%s: %d kiem, %d hong\n", name, checkTotal, checkFailures), \
   checkFailures == 0 ? 0 : 1)

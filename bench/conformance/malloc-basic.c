#include "common.h"

int main(void) {
  constexpr int N = 7;
  static const size_t sizes[N] = { 1, 8, 24, 100, 4096, 65536, 1 << 20 };
  for (int i = 0; i < N; i++) {
    unsigned char *p = malloc(sizes[i]);
    CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
    memset(p, 0xA5, sizes[i]);
    for (size_t j = 0; j < sizes[i]; j++) {
      CONF_CHECK(p[j] == 0xA5, "malloc memory did not keep its content");
    }
    free(p);
  }
  CONF_PASS();
}

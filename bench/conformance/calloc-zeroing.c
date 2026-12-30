#include "common.h"

int main(void) {
  constexpr size_t N = 8192;
  unsigned char *p = calloc(64, 128);
  CONF_CHECK(p != NULL, "calloc returned NULL for a moderate size");
  for (size_t i = 0; i < N; i++) {
    CONF_CHECK(p[i] == 0, "calloc memory is not zeroed");
  }
  free(p);
  void *q = calloc(0, 16);
  if (q != NULL) {
    free(q);
  }
  void *r = calloc(16, 0);
  if (r != NULL) {
    free(r);
  }
  CONF_PASS();
}

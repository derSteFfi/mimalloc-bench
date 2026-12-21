#include "common.h"

int main(void) {
  for (size_t size = 1; size <= 96; size++) {
    void *p = malloc(size);
    CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
    if (((uintptr_t)p % _Alignof(max_align_t)) != 0) {
      CONF_FAIL("malloc result is not max_align_t aligned");
    }
    free(p);
  }
  CONF_PASS();
}

#define _POSIX_C_SOURCE 200112L
#include "common.h"

int main(void) {
  static const size_t aligns[] = { 8, 16, 64, 256, 4096 };
  for (size_t i = 0; i < sizeof(aligns) / sizeof(aligns[0]); i++) {
    void *p = NULL;
    int rc = posix_memalign(&p, aligns[i], 1024);
    CONF_CHECK(rc == 0, "posix_memalign failed for a valid alignment");
    CONF_CHECK(p != NULL, "posix_memalign returned a null pointer with rc 0");
    if (((uintptr_t)p % aligns[i]) != 0) {
      CONF_FAIL("posix_memalign result is not aligned");
    }
    free(p);
  }
  CONF_PASS();
}

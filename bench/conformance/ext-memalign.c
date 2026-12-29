#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

extern void *memalign(size_t, size_t);

int main(void) {
  int origin = interposed_by_allocator("memalign");
  if (origin == 0) {
    CONF_SKIP("memalign comes from libc, not the allocator");
  }
  if (origin == 2) {
    CONF_FAIL("allocator does not interpose memalign (libc fallback is unsafe with interposed malloc/free)");
  }
  static const size_t aligns[] = { 16, 64, 256, 4096 };
  for (size_t i = 0; i < sizeof(aligns) / sizeof(aligns[0]); i++) {
    void *p = memalign(aligns[i], 1024);
    CONF_CHECK(p != NULL, "memalign returned NULL for a valid request");
    if (((uintptr_t)p % aligns[i]) != 0) {
      CONF_FAIL("memalign result is not aligned to the requested alignment");
    }
    memset(p, 0x2D, 1024);
    free(p);
  }
  CONF_PASS();
}

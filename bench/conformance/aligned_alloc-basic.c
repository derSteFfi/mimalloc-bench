#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

int main(void) {
  Dl_info info;
  if (dladdr((void *)aligned_alloc, &info) == 0) {
    CONF_SKIP("aligned_alloc symbol origin unknown");
  }
  const char *lib = info.dli_fname ? info.dli_fname : "";
  if (strstr(lib, "libc.so") != NULL || strstr(lib, "libc-") != NULL) {
    CONF_SKIP("aligned_alloc comes from libc, not the allocator");
  }
  static const size_t aligns[] = { 8, 64, 256, 4096 };
  for (size_t i = 0; i < sizeof(aligns) / sizeof(aligns[0]); i++) {
    unsigned char *p = aligned_alloc(aligns[i], aligns[i] * 10);
    CONF_CHECK(p != NULL, "aligned_alloc returned NULL for a valid request");
    if (((uintptr_t)p % aligns[i]) != 0) {
      CONF_FAIL("aligned_alloc result is not aligned to the requested alignment");
    }
    memset(p, 0x7E, aligns[i] * 10);
    free(p);
  }
  CONF_PASS();
}

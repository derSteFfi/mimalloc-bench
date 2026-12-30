#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

int main(void) {
  int origin = interposed_by_allocator("aligned_alloc");
  if (origin == 0) {
    CONF_SKIP("aligned_alloc comes from libc, not the allocator");
  }
  if (origin == 2) {
    CONF_FAIL("allocator does not interpose aligned_alloc (libc fallback is unsafe with interposed malloc/free)");
  }
  static const size_t reqs[][2] = { { 8, 12 }, { 64, 100 }, { 4096, 4097 } };
  for (size_t i = 0; i < sizeof(reqs) / sizeof(reqs[0]); i++) {
    unsigned char *p = aligned_alloc(reqs[i][0], reqs[i][1]);
    if (p == NULL) {
      CONF_FAIL("aligned_alloc rejected a non-multiple size (C23 removed that requirement)");
    }
    if (((uintptr_t)p % reqs[i][0]) != 0) {
      CONF_FAIL("aligned_alloc result is not aligned to the requested alignment");
    }
    memset(p, 0x7A, reqs[i][1]);
    free(p);
  }
  CONF_PASS();
}

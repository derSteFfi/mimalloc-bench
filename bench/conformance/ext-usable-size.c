#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

extern size_t malloc_usable_size(void *);

int main(void) {
  int origin = interposed_by_allocator("malloc_usable_size");
  if (origin == 0) {
    CONF_SKIP("malloc_usable_size comes from libc, not the allocator");
  }
  if (origin == 2) {
    CONF_FAIL("allocator does not interpose malloc_usable_size (libc fallback is unsafe on memory from interposed malloc)");
  }
  void *p = malloc(64);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  CONF_CHECK(malloc_usable_size(p) >= 64, "malloc_usable_size reported less than the requested size");
  CONF_CHECK(malloc_usable_size(NULL) == 0, "malloc_usable_size(NULL) is not 0");
  free(p);
  CONF_PASS();
}

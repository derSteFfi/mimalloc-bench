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
  static const size_t sizes[] = { 1, 100, 4096 };
  for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
    unsigned char *p = malloc(sizes[i]);
    CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
    size_t usable = malloc_usable_size(p);
    CONF_CHECK(usable >= sizes[i], "malloc_usable_size reported less than the requested size");
    memset(p, 0x5A, usable);
    for (size_t j = 0; j < usable; j++) {
      CONF_CHECK(p[j] == 0x5A, "memory in the usable region is not writable");
    }
    free(p);
  }
  CONF_PASS();
}

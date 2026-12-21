#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

extern size_t malloc_usable_size(void *);

int main(void) {
  Dl_info info;
  if (dladdr((void *)malloc_usable_size, &info) == 0) {
    CONF_SKIP("malloc_usable_size symbol origin unknown");
  }
  const char *lib = info.dli_fname ? info.dli_fname : "";
  if (strstr(lib, "libc.so") != NULL || strstr(lib, "libc-") != NULL) {
    CONF_SKIP("malloc_usable_size comes from libc, not the allocator");
  }
  void *p = malloc(64);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  CONF_CHECK(malloc_usable_size(p) >= 64, "malloc_usable_size reported less than the requested size");
  CONF_CHECK(malloc_usable_size(NULL) == 0, "malloc_usable_size(NULL) is not 0");
  free(p);
  CONF_PASS();
}

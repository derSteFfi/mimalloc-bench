#define _GNU_SOURCE
#include <dlfcn.h>
#include "common.h"

extern void *reallocarray(void *, size_t, size_t);

int main(void) {
  Dl_info info;
  if (dladdr((void *)reallocarray, &info) == 0) {
    CONF_SKIP("reallocarray symbol origin unknown");
  }
  const char *lib = info.dli_fname ? info.dli_fname : "";
  if (strstr(lib, "libc.so") != NULL || strstr(lib, "libc-") != NULL) {
    CONF_SKIP("reallocarray comes from libc, not the allocator");
  }
  void *p = reallocarray(NULL, 10, 64);
  CONF_CHECK(p != NULL, "reallocarray(NULL, 10, 64) did not allocate");
  memset(p, 0x63, 640);
  void *q = reallocarray(p, 32, 64);
  CONF_CHECK(q != NULL, "reallocarray grow failed");
  for (int i = 0; i < 640; i++) {
    CONF_CHECK(((unsigned char *)q)[i] == 0x63, "reallocarray did not preserve the original content");
  }
  free(q);
  void *r = reallocarray(NULL, SIZE_MAX / 2, 3);
  CONF_CHECK(r == NULL, "reallocarray did not detect the size overflow");
  CONF_PASS();
}

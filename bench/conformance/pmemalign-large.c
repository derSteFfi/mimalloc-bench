#define _POSIX_C_SOURCE 200112L
#include <errno.h>
#include "common.h"

int main(void) {
  constexpr size_t ALIGN = 1 << 16;
  constexpr size_t SIZE = 64;
  void *p = NULL;
  int rc = posix_memalign(&p, ALIGN, SIZE);
  if (rc == ENOMEM) {
    CONF_PASS();
  }
  CONF_CHECK(rc == 0, "posix_memalign failed with an unexpected error for a 64 KiB alignment");
  CONF_CHECK(p != NULL, "posix_memalign returned 0 but no pointer");
  CONF_CHECK(((uintptr_t)p % ALIGN) == 0, "posix_memalign result is not aligned to the requested 64 KiB alignment");
  memset(p, 0x6D, SIZE);
  for (int i = 0; i < SIZE; i++) {
    CONF_CHECK(((unsigned char *)p)[i] == 0x6D, "posix_memalign memory did not keep its content");
  }
  free(p);
  CONF_PASS();
}

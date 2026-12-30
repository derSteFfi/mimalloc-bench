#define _POSIX_C_SOURCE 200112L
#include <errno.h>
#include "common.h"

int main(void) {
  void *anchor = malloc(8);
  CONF_CHECK(anchor != NULL, "malloc returned NULL for a small size");
  void *p = (void *)1;
  int rc = posix_memalign(&p, 64, 0);
  if (rc == ENOMEM) {
    free(anchor);
    CONF_PASS();
  }
  CONF_CHECK(rc == 0, "posix_memalign(&p, 64, 0) failed with an unexpected error");
  CONF_CHECK(p != (void *)1, "posix_memalign returned 0 without setting the pointer");
  CONF_CHECK(p == NULL || p != anchor, "posix_memalign zero-size pointer aliases a live allocation");
  if (p != NULL) {
    free(p);
  }
  free(anchor);
  CONF_PASS();
}

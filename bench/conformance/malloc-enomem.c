#define _POSIX_C_SOURCE 200112L
#include <errno.h>
#include "common.h"

int main(void) {
  errno = 0;
  void *p = malloc(SIZE_MAX);
  CONF_CHECK(p == NULL, "malloc(SIZE_MAX) succeeded");
  CONF_CHECK(errno == ENOMEM, "malloc(SIZE_MAX) returned NULL without errno set to ENOMEM");
  CONF_PASS();
}

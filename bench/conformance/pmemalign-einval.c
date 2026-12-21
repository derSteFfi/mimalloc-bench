#define _POSIX_C_SOURCE 200112L
#include <errno.h>
#include "common.h"

int main(void) {
  void *p = NULL;
  CONF_CHECK(posix_memalign(&p, 24, 64) == EINVAL, "posix_memalign accepted a non-power-of-two alignment");
  CONF_CHECK(posix_memalign(&p, sizeof(void *) / 2, 64) == EINVAL, "posix_memalign accepted an alignment smaller than sizeof(void*)");
  CONF_PASS();
}

#include "common.h"

int main(void) {
  void *p = realloc(NULL, 128);
  CONF_CHECK(p != NULL, "realloc(NULL, n) did not allocate");
  memset(p, 0x5A, 128);
  free(p);
  CONF_PASS();
}

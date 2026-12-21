#include "common.h"

int main(void) {
  void *p = calloc(SIZE_MAX / 2, 3);
  CONF_CHECK(p == NULL, "calloc did not detect the size overflow");
  void *q = calloc(SIZE_MAX, 1);
  CONF_CHECK(q == NULL, "calloc did not detect the size overflow");
  void *r = calloc(SIZE_MAX, SIZE_MAX);
  CONF_CHECK(r == NULL, "calloc did not detect the size overflow");
  CONF_PASS();
}

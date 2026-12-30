#include "common.h"

int main(void) {
  constexpr size_t SIZE = 64;
  unsigned char *p = malloc(SIZE);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  memset(p, 0x9D, SIZE);
  unsigned char *q = realloc(p, SIZE);
  CONF_CHECK(q != NULL, "same-size realloc failed");
  for (int i = 0; i < SIZE; i++) {
    CONF_CHECK(q[i] == 0x9D, "same-size realloc did not preserve the content");
  }
  free(q);
  CONF_PASS();
}

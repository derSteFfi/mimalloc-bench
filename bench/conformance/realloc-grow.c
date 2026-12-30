#include "common.h"

int main(void) {
  constexpr size_t OLD = 16;
  constexpr size_t NEW = 4096;
  unsigned char *p = malloc(OLD);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  memset(p, 0x3C, OLD);
  unsigned char *q = realloc(p, NEW);
  CONF_CHECK(q != NULL, "realloc to a larger size failed");
  for (size_t i = 0; i < OLD; i++) {
    CONF_CHECK(q[i] == 0x3C, "realloc did not preserve the original content");
  }
  free(q);
  CONF_PASS();
}

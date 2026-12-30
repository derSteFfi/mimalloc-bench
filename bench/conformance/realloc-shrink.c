#include "common.h"

int main(void) {
  constexpr size_t OLD = 4096;
  constexpr size_t NEW = 16;
  unsigned char *p = malloc(OLD);
  CONF_CHECK(p != NULL, "malloc returned NULL for a moderate size");
  memset(p, 0xC3, OLD);
  unsigned char *q = realloc(p, NEW);
  CONF_CHECK(q != NULL, "realloc to a smaller size failed");
  for (size_t i = 0; i < NEW; i++) {
    CONF_CHECK(q[i] == 0xC3, "realloc did not preserve the original content");
  }
  free(q);
  CONF_PASS();
}

#include "common.h"

int main(void) {
  void *p = malloc(8);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  void *q = realloc(p, 0);
  if (q != NULL) {
    free(q);
  }
  CONF_PASS();
}

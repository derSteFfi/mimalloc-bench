#include "common.h"

int main(void) {
  void *anchor = malloc(8);
  CONF_CHECK(anchor != NULL, "malloc returned NULL for a small size");
  void *p = realloc(NULL, 0);
  if (p != NULL) {
    CONF_CHECK(p != anchor, "realloc(NULL, 0) returned a pointer that is in use");
    free(p);
  }
  free(anchor);
  CONF_PASS();
}

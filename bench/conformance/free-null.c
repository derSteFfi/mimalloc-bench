#include "common.h"

int main(void) {
  free(NULL);
  void *p = malloc(8);
  CONF_CHECK(p != NULL, "malloc returned NULL for a small size");
  free(p);
  free(NULL);
  CONF_PASS();
}

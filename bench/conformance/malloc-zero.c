#include "common.h"

int main(void) {
  void *p = malloc(0);
  if (p != NULL) {
    free(p);
  }
  CONF_PASS();
}

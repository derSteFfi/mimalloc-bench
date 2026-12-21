#define _POSIX_C_SOURCE 200809L
#include "common.h"

int main(void) {
  const char *s = "conformance strdup check";
  char *d = strdup(s);
  CONF_CHECK(d != NULL, "strdup returned NULL");
  CONF_CHECK(strcmp(d, s) == 0, "strdup copy does not match");
  free(d);
  char *n = strndup(s, 10);
  CONF_CHECK(n != NULL, "strndup returned NULL");
  CONF_CHECK(strlen(n) == 10 && strncmp(n, s, 10) == 0, "strndup copy does not match");
  free(n);
  CONF_PASS();
}

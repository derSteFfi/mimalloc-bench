#define _POSIX_C_SOURCE 200809L
#include "common.h"
#include <stdio.h>

int main(void) {
  FILE *f = tmpfile();
  CONF_CHECK(f != NULL, "tmpfile failed");
  fputs("conformance getline line\n", f);
  rewind(f);
  char *line = NULL;
  size_t cap = 0;
  ssize_t n = getline(&line, &cap, f);
  CONF_CHECK(n > 0, "getline failed on a one-line stream");
  CONF_CHECK(line != NULL, "getline did not allocate a buffer");
  CONF_CHECK(strncmp(line, "conformance getline line", (size_t)n - 1) == 0, "getline content does not match");
  free(line);
  fclose(f);
  CONF_PASS();
}

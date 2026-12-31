/* interpose-probe.c: verify that the LD_PRELOADed allocator interposes
 * malloc and free. A library can load cleanly - it shows up in
 * /proc/self/maps - while exporting neither symbol, so every
 * allocation silently goes to libc (libsg.so did exactly that for a
 * year before this probe existed). bench.sh runs it under LD_PRELOAD
 * with the preloaded library path as argv[1]; each symbol that does
 * not resolve into it is noted and the probe exits non-zero.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int resolves_into_preloaded(void *sym, const char *what, const char *want, const char *wantbase) {
  Dl_info info;
  if (dladdr(sym, &info) == 0) {
    fprintf(stderr, "could not determine the origin of %s\n", what);
    return 0;
  }
  const char *lib = info.dli_fname ? info.dli_fname : "";
  const char *libbase = strrchr(lib, '/');
  libbase = libbase ? libbase + 1 : lib;
  return strcmp(lib, want) == 0 || strcmp(libbase, wantbase) == 0;
}

int main(int argc, char **argv) {
  (void)argc;
  const char *want = argv[1];
  const char *wantbase = strrchr(want, '/');
  wantbase = wantbase ? wantbase + 1 : want;
  int m = resolves_into_preloaded((void *)malloc, "malloc", want, wantbase);
  int f = resolves_into_preloaded((void *)free, "free", want, wantbase);
  if (!m)
    fprintf(stderr, "malloc does not resolve into the preloaded library\n");
  if (!f)
    fprintf(stderr, "free does not resolve into the preloaded library\n");
  return (m && f) ? 0 : 1;
}

#ifndef CONFORMANCE_COMMON_H
#define CONFORMANCE_COMMON_H

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* exit contract: 0 pass, 1 fail, 77 skip */
#define CONF_PASS() return 0
#define CONF_SKIP(reason) do { printf("skip: %s\n", (reason)); return 77; } while (0)
#define CONF_FAIL(reason)  do { printf("FAIL: %s\n", (reason)); return 1; } while (0)
#define CONF_CHECK(cond, reason) do { if (!(cond)) CONF_FAIL(reason); } while (0)

#if !defined(__GLIBC__) || defined(__USE_GNU)
/* 0 = no LD_PRELOAD (sys baseline), 1 = symbol interposed by the
   preloaded library, 2 = preloaded library does not provide it */
static inline int interposed_by_allocator(const char *symbol) {
  const char *pre = getenv("LD_PRELOAD");
  void *def;
  Dl_info info;
  const char *base, *slash, *p;
  if (pre == NULL || *pre == '\0') {
    return 0;
  }
  def = dlsym(RTLD_DEFAULT, symbol);
  if (def == NULL || dladdr(def, &info) == 0 || info.dli_fname == NULL) {
    return 0;
  }
  slash = strrchr(info.dli_fname, '/');
  base = slash ? slash + 1 : info.dli_fname;
  for (p = pre; *p != '\0';) {
    const char *end = strchr(p, ':');
    size_t len = (end != NULL) ? (size_t)(end - p) : strlen(p);
    const char *ename = p, *eslash = NULL;
    size_t i, blen = strlen(base);
    for (i = 0; i < len; i++) {
      if (p[i] == '/') {
        eslash = p + i;
      }
    }
    if (eslash != NULL) {
      ename = eslash + 1;
    }
    if (p + len - ename == blen && strncmp(ename, base, blen) == 0) {
      return 1;
    }
    if (end == NULL) {
      break;
    }
    p = end + 1;
  }
  return 2;
}
#endif

#endif

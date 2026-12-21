#ifndef CONFORMANCE_COMMON_H
#define CONFORMANCE_COMMON_H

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

#endif

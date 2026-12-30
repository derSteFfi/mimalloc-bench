#define _POSIX_C_SOURCE 200809L
#include "common.h"
#include <pthread.h>
#include <stdatomic.h>

constexpr int THREADS = 4;
constexpr int ROUNDS = 5000;

static atomic_int alloc_failed;
static atomic_int corrupt;

static unsigned next(unsigned seed) {
  return seed * 1103515245u + 12345u;
}

static void verify(const unsigned char *p, size_t size, unsigned char pat) {
  for (size_t j = 0; j < size; j++) {
    if (p[j] != pat) {
      atomic_store(&corrupt, 1);
      return;
    }
  }
}

static void *churn(void *arg) {
  unsigned seed = (unsigned)(uintptr_t)arg * 2654435761u + 1;
  for (int i = 0; i < ROUNDS; i++) {
    seed = next(seed);
    size_t size = (seed >> 16) % 512 + 1;
    unsigned char *p = malloc(size);
    if (p == NULL) {
      atomic_store(&alloc_failed, 1);
      return NULL;
    }
    unsigned char pat = (unsigned char)(seed >> 24) | 1;
    memset(p, pat, size);
    verify(p, size, pat);
    if (i % 8 == 0) {
      seed = next(seed);
      size_t newsize = (seed >> 16) % 512 + 1;
      unsigned char *q = realloc(p, newsize);
      if (q == NULL) {
        atomic_store(&alloc_failed, 1);
        free(p);
        return NULL;
      }
      pat = (unsigned char)(seed >> 24) | 1;
      memset(q, pat, newsize);
      verify(q, newsize, pat);
      p = q;
    }
    free(p);
  }
  return NULL;
}

int main(void) {
  pthread_t t[THREADS];
  for (uintptr_t i = 0; i < THREADS; i++) {
    CONF_CHECK(pthread_create(&t[i], NULL, churn, (void *)i) == 0, "pthread_create failed");
  }
  for (int i = 0; i < THREADS; i++) {
    CONF_CHECK(pthread_join(t[i], NULL) == 0, "pthread_join failed");
  }
  CONF_CHECK(atomic_load(&alloc_failed) == 0, "malloc/realloc returned NULL under thread churn");
  CONF_CHECK(atomic_load(&corrupt) == 0, "concurrent allocations corrupted their content");
  CONF_PASS();
}

#define _POSIX_C_SOURCE 200809L
#include "common.h"
#include <pthread.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

static void *churn(void *arg) {
  (void)arg;
  for (int i = 0; i < 20000; i++) {
    void *p = malloc(64);
    if (p) free(p);
  }
  return NULL;
}

int main(void) {
  pthread_t t[2];
  for (int i = 0; i < 2; i++) {
    CONF_CHECK(pthread_create(&t[i], NULL, churn, NULL) == 0, "pthread_create failed");
  }
  for (int i = 0; i < 4; i++) {
    pid_t pid = fork();
    CONF_CHECK(pid >= 0, "fork failed");
    if (pid == 0) {
      void *p = malloc(4096);
      if (p != NULL) {
        memset(p, 0x11, 4096);
        free(p);
        _exit(0);
      }
      _exit(1);
    }
    int status = 0;
    CONF_CHECK(waitpid(pid, &status, 0) == pid, "waitpid failed");
    CONF_CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 0, "forked child could not use the heap");
  }
  for (int i = 0; i < 2; i++) {
    pthread_join(t[i], NULL);
  }
  CONF_PASS();
}

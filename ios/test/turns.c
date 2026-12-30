// turns.c: two programs on one processor, which take turns and look at N pages of their own each time: whether the engine still knows a program's pages when it comes back (HV_STASH_CAP). The first program of a machine.
#define _GNU_SOURCE
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/reboot.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static volatile char *m; static long look(int n) { long s = 0; for (int i = 0; i < n; i++) s += m[i * 4096l + (i & 63) * 64]; return s; }
int main(void) { cpu_set_t c; CPU_ZERO(&c); CPU_SET(0, &c); sched_setaffinity(0, sizeof c, &c); setvbuf(stdout, NULL, _IONBF, 0); const int ns[] = {64, 512, 1024, 2048, 4096, 7000};
    for (int k = 0; k < 6; k++) { int n = ns[k], a[2], b[2]; char x = 0; (void)!pipe(a); (void)!pipe(b); int me = fork(); m = mmap(NULL, (size_t)n * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); madvise((void *)m, (size_t)n * 4096, MADV_NOHUGEPAGE); for (int i = 0; i < n; i++) m[i * 4096l] = 1;
        if (!me) { close(a[1]); while (read(a[0], &x, 1) == 1) { look(n); (void)!write(b[1], &x, 1); } _exit(0); } close(a[0]); int r = n < 1000 ? 300 : 60; double t = 0; for (int i = -5; i < r; i++) { if (!i) t = now(); look(n); (void)!write(a[1], &x, 1); (void)!read(b[0], &x, 1); } t = now() - t; close(a[1]); close(b[0]); close(b[1]); printf("turns: %d pages: %.0f us a round\n", n, t / r); munmap((void *)m, (size_t)n * 4096); }
    sync(); reboot(RB_POWER_OFF); return 0; }

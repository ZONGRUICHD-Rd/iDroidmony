// the first program of a machine: how long do two threads on two processors take to wake each other, and how long does a small read from the disk take?
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static void on(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c, &s); sched_setaffinity(0, sizeof s, &s); }
static int a[2], b[2]; static void *echo(void *p) { on(1); char c; while (read(a[0], &c, 1) == 1 && c) write(b[1], &c, 1); return p; }
static int cmp(const void *x, const void *y) { double p = *(double *)x, q = *(double *)y; return p < q ? -1 : p > q; }
static void tell(const char *w, double *t, int n) { double s = 0; for (int i = 0; i < n; i++) s += t[i]; qsort(t, n, sizeof *t, cmp); printf("waits: %s: %d, mean %.0f us, middle %.0f, 95%% below %.0f, worst %.0f\n", w, n, s / n, t[n / 2], t[n * 95 / 100], t[n - 1]); }
int main(void) { mount("d", "/dev", "devtmpfs", 0, 0); int k = open("/dev/console", O_RDWR); dup2(k, 0); dup2(k, 1); dup2(k, 2); static double t[8000]; pipe(a); pipe(b); pthread_t h; pthread_create(&h, 0, echo, 0); on(0); sleep(1); char c = 1; int n = 0; for (double e = now() + 8e6; n < 8000 && now() < e; n++) { double s = now(); write(a[1], &c, 1); read(b[0], &c, 1); t[n] = now() - s; } tell("there and back", t, n);
    n = 0; for (double e = now() + 5e6; n < 8000 && now() < e; n++) { usleep(2000); double s = now(); write(a[1], &c, 1); read(b[0], &c, 1); t[n] = now() - s; } tell("after a pause", t, n); c = 0; write(a[1], &c, 1);
    int f = open("/dev/vda", O_RDONLY | O_DIRECT); uint32_t *p; posix_memalign((void **)&p, 4096, 65536); int bad = 0; uint32_t x = 1; for (int cpu = 0; cpu < 2; cpu++) { on(cpu); n = 0; for (double e = now() + 5e6; n < 8000 && now() < e; n++) { x = x * 1664525 + 1013904223; uint32_t at = x >> 20 & 1023; double s = now(); if (pread(f, p, 4096, (off_t)at * 4096) != 4096 || p[7] != at) bad++; t[n] = now() - s; } tell(cpu ? "4 KB, asked by the second processor" : "4 KB from the disk", t, n); } printf("waits: %s, %d wrong\n", bad ? "BAD" : "good", bad); fflush(stdout); sleep(1); reboot(RB_POWER_OFF); for (;;) pause(); }

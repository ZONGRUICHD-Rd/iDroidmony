// spaces.c: many address spaces on all processors at once: does a program ever see memory as it was before it was taken away, or another program's? Big ranges are unmapped (Linux then drops an address space as a whole), programs split and change
// their memory while the other half still reads it, and threads of one program look from other processors. The first program of a machine, or run by hand; prints "spaces: good" or what was wrong.
#define _GNU_SOURCE
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/reboot.h>
#include <sys/mount.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <fcntl.h>
#ifndef MANY
#define MANY 220 // -DMANY=3000: more than the engine keeps of a program
#endif
enum { STEP = 5, PAGES = MANY, AT = STEP * 4096 / 8 }; // a range Linux drops by address space (more than 512 pages), but few enough pages in use that the engine keeps their entries while others run
static uint64_t *m; static volatile int phase, seen, stop; static int me, cpus;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static void on(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c % cpus, &s); sched_setaffinity(0, sizeof s, &s); }
static void bad(const char *w, int p, uint64_t v, uint64_t x) { printf("spaces: BAD: %s: program %d page %d: %llx, not %llx\n", w, me, p, (unsigned long long)v, (unsigned long long)x); fflush(stdout); _exit(1); }
static uint64_t mark(int who, int k, int p) { return (uint64_t)(who + 1) << 48 | (uint64_t)k << 16 | (uint64_t)p; }
static void fill(int who, int k) { for (int p = 0; p < PAGES; p++) m[p * AT] = mark(who, k, p); }
static void check(const char *w, int who, int k) { for (int p = 0; p < PAGES; p++) if (m[p * AT] != mark(who, k, p)) bad(w, p, m[p * AT], mark(who, k, p)); }
static void *look(void *a) { on(me + 1); int k = 0; while (!stop) { int f = __atomic_load_n(&phase, __ATOMIC_ACQUIRE); if (f == k) { sched_yield(); continue; } k = f; if (k & 1) check("another thread", me, k); else for (int p = 0; p < PAGES; p++) if (m[p * AT]) bad("another thread, new memory", p, m[p * AT], 0); __atomic_store_n(&seen, k, __ATOMIC_RELEASE); } return a; }
static void tell(int k) { __atomic_store_n(&phase, k, __ATOMIC_RELEASE); while (__atomic_load_n(&seen, __ATOMIC_ACQUIRE) != k) sched_yield(); }
static int work(double end) { on(me); m = mmap(NULL, PAGES * STEP * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); pthread_t t; pthread_create(&t, NULL, look, NULL); int k = 1, rounds = 0;
    while (now() < end) { if (me & 1) { fill(me, k); tell(k); if (mmap(m, PAGES * STEP * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) != m) return 1; k++; tell(k); k++; rounds++; continue; } /* the plainest case: nothing but the one drop tells the other processor */
        fill(me, k); tell(k); pid_t c = fork(); if (!c) { on(me + rounds); check("after the split", me, k); fill(me + 100, k); check("the child's own", me + 100, k); _exit(0); }
        for (int p = 0; p < PAGES; p += 3) { m[p * AT] = mark(me, k, p) ^ 1; } for (int p = 0; p < PAGES; p++) if (m[p * AT] != (mark(me, k, p) ^ (p % 3 ? 0 : 1))) bad("the parent's own", p, m[p * AT], mark(me, k, p));
        int s; waitpid(c, &s, 0); if (s) return 1; mprotect(m, PAGES * STEP * 4096, PROT_READ); mprotect(m, PAGES * STEP * 4096, PROT_READ | PROT_WRITE);
        if (mmap(m, PAGES * STEP * 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) != m) return 1; k++; for (int p = 0; p < PAGES; p++) if (m[p * AT]) bad("new memory", p, m[p * AT], 0); tell(k); k++; rounds++; }
    stop = 1; pthread_join(t, NULL); printf("spaces: program %d: %d rounds\n", me, rounds); fflush(stdout); return 0; }
int main(int n, char **v) { int first = getpid() == 1; if (first) { mount("devtmpfs", "/dev", "devtmpfs", 0, NULL); int f = open("/dev/console", O_RDWR); if (f >= 0) { dup2(f, 1); dup2(f, 2); } } cpus = (int)sysconf(_SC_NPROCESSORS_ONLN); double end = now() + (n > 1 ? atof(v[1]) : getenv("secs") ? atof(getenv("secs")) : 20); int many = cpus * 2 + 1, wrong = 0; printf("spaces: %d processors\n", cpus); fflush(stdout);
    for (int i = 0; i < many; i++) if (!fork()) { me = i; _exit(work(end)); } for (int i = 0; i < many; i++) { int s = 0; wait(&s); wrong |= s; } puts(wrong ? "spaces: BAD" : "spaces: good"); puts("spaces: end"); fflush(stdout); if (first) { sync(); reboot(RB_POWER_OFF); } return wrong != 0; }

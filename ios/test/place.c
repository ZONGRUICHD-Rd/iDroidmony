// place.c: what it costs to make new code visible to the processors, as the engine does it (host/jit_region.c, hv_translate_place): cc -O2 -pthread place.c && ./a.out
// Several threads at once write small functions into memory of their own and run them. "two": the memory is mapped twice, once to write and once to run, as on a phone. "one": Apple's MAP_JIT.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach/mach.h>
#include <mach/mach_time.h>
#else
#include <sys/syscall.h>
#endif
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static inline void ic(char *a, size_t n) { for (uintptr_t k = (uintptr_t)a & ~63ul; k < (uintptr_t)a + n; k += 64) __asm__ volatile("ic ivau, %0" ::"r"(k) : "memory"); }
static char *X; static intptr_t W; static size_t PART; static int ROUNDS, PIECES; static volatile int ready, start;
typedef struct { int n; double t[6]; double worst; } Arg;
static void *work(void *p) {
    Arg *a = p; char *x = X + PART * (size_t)a->n; uint32_t hot[24], cold[20]; for (int i = 0; i < 24; i++) hot[i] = 0xd503201f; for (int i = 0; i < 20; i++) cold[i] = 0xd503201f; hot[0] = 0x52800000; hot[23] = 0xd65f03c0; cold[19] = 0xd65f03c0;
    __atomic_fetch_add(&ready, 1, __ATOMIC_SEQ_CST); while (!start) usleep(50);
    for (int r = 0; r < ROUNDS; r++) { char *h = x, *c = x + PART;
        for (int k = 0; k < PIECES; k++) { c -= 80; double t0 = now();
#ifdef __APPLE__
            if (!W) pthread_jit_write_protect_np(0);
#endif
            memcpy(h + W, hot, 96); memcpy(c + W, cold, 80); double t1 = now();
#ifdef __APPLE__
            if (!W) pthread_jit_write_protect_np(1);
#else
            for (uintptr_t q = (uintptr_t)h & ~63ul; q < (uintptr_t)h + 96; q += 64) __asm__ volatile("dc cvau, %0" ::"r"(q) : "memory"); for (uintptr_t q = (uintptr_t)c & ~63ul; q < (uintptr_t)c + 80; q += 64) __asm__ volatile("dc cvau, %0" ::"r"(q) : "memory");
#endif
            __asm__ volatile("dsb ish" ::: "memory"); double t2 = now(); ic(h, 96); ic(c, 80); double t3 = now(); __asm__ volatile("dsb ish\n\tisb" ::: "memory"); double t4 = now(); ((int (*)(void))(void *)h)(); double t5 = now();
            a->t[0] += t1 - t0; a->t[1] += t2 - t1; a->t[2] += t3 - t2; a->t[3] += t4 - t3; a->t[4] += t5 - t4; if (t5 - t0 > a->worst) a->worst = t5 - t0; h += 96; } }
    return NULL;
}
static int map(int two, size_t n) {
#ifdef __APPLE__
    if (!two) { X = mmap(NULL, n, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0); W = 0; return X == MAP_FAILED; }
    X = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (X == MAP_FAILED) return 1; vm_address_t w = 0; vm_prot_t a, b; if (vm_remap(mach_task_self(), &w, n, 0, VM_FLAGS_ANYWHERE, mach_task_self(), (vm_address_t)X, FALSE, &a, &b, VM_INHERIT_NONE) || mprotect(X, n, PROT_READ | PROT_EXEC)) return 1; W = (char *)w - X; return 0;
#else
    if (!two) { X = mmap(NULL, n, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0); W = 0; return X == MAP_FAILED; }
    int f = (int)syscall(SYS_memfd_create, "x", 0); if (f < 0 || ftruncate(f, (off_t)n)) return 1; X = mmap(NULL, n, PROT_READ | PROT_EXEC, MAP_SHARED, f, 0); char *w = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0); close(f); W = w - X; return X == MAP_FAILED || w == MAP_FAILED;
#endif
}
int main(void) {
    PART = 2 << 20; PIECES = (int)(PART / 176) - 2; const int cores = (int)sysconf(_SC_NPROCESSORS_ONLN);
    for (int two = 0; two < 2; two++) for (int n = 1; n <= 8 && n <= cores; n *= 2) for (int again = 0; again < 2; again++) { // first over fresh memory, then over the same again
        static Arg a[8]; static pthread_t t[8]; if (!again) { if (map(two, PART * (size_t)n)) { perror("map"); return 1; } } ROUNDS = again ? 2 : 1; memset(a, 0, sizeof a); ready = start = 0;
        for (int i = 0; i < n; i++) { a[i].n = i; pthread_create(&t[i], NULL, work, &a[i]); } while (ready < n) usleep(50); start = 1; for (int i = 0; i < n; i++) pthread_join(t[i], NULL);
        double s[5] = {0}, all = 0, worst = 0, k = (double)n * ROUNDS * PIECES; for (int i = 0; i < n; i++) { for (int j = 0; j < 5; j++) s[j] += a[i].t[j], all += a[i].t[j]; if (a[i].worst > worst) worst = a[i].worst; }
        printf("%s, %d threads, %s: %6.2f us a piece (write %.2f, first wait %.2f, lines %.2f, last wait %.2f, first run %.2f; worst %.0f)\n", two ? "two" : "one", n, again ? "again" : "fresh", all / k, s[0] / k, s[1] / k, s[2] / k, s[3] / k, s[4] / k, worst); fflush(stdout);
        if (again) { if (W) munmap(X + W, PART * (size_t)n); munmap(X, PART * (size_t)n); } }
}

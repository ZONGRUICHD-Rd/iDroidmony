// place.c: what it costs to make new code visible to the processors, piece by piece and several at once: cc -O2 -pthread place.c && ./a.out
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <libkern/OSCacheControl.h>
#endif
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e6 + t.tv_nsec / 1e3; }
static volatile int stop; static void *busy(void *p) { volatile uint64_t *x = p; while (!stop) for (int i = 0; i < 1000; i++) x[i & 63] += i; return NULL; }
static inline void dsb(void) { __asm__ volatile("dsb ish" ::: "memory"); }
static inline void ic(char *a, size_t n) { for (uintptr_t k = (uintptr_t)a & ~63ul; k < (uintptr_t)a + n; k += 64) __asm__ volatile("ic ivau, %0" ::"r"(k) : "memory"); }
int main(void) {
    uint64_t ctr = 0;
#ifndef __APPLE__
    __asm__("mrs %0, ctr_el0" : "=r"(ctr)); printf("ctr %llx: IDC %d DIC %d\n", (unsigned long long)ctr, (int)(ctr >> 28 & 1), (int)(ctr >> 29 & 1));
#endif
    size_t N = 64 << 20; static uint64_t pad[8][64]; char src[256]; memset(src, 0x1f, sizeof src);
#ifdef __APPLE__
    char *m = mmap(NULL, N, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0); if (m == MAP_FAILED) { perror("mmap"); return 1; } pthread_jit_write_protect_np(0);
#else
    char *m = mmap(NULL, N, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
#endif
    memset(m, 0, N);
    for (int others = 0; others <= 3; others += 3) { pthread_t t[3]; stop = 0; for (int i = 0; i < others; i++) pthread_create(&t[i], NULL, busy, pad[i]);
        for (int batch = 1; batch <= 32; batch *= 2) { int K = 20000 / batch; double w = 0, a = 0, b = 0, c = 0; size_t at = 0;
            for (int k = 0; k < K; k++) { if (at + 400 * batch > N) at = 0; double t0 = now(); memcpy(m + at, src, 128); for (int j = 1; j < batch; j++) memcpy(m + at + j * 180, src, 180); double t1 = now(); dsb(); double t2 = now(); ic(m + at, 180 * batch); double t3 = now(); dsb(); __asm__ volatile("isb"); double t4 = now(); w += t1 - t0; a += t2 - t1; b += t3 - t2; c += t4 - t3; at += 180 * batch; }
            printf("%d others busy, %2d pieces at once: %6.2f us a piece (write %.2f, first wait %.2f, lines %.2f, last wait %.2f)\n", others, batch, (w + a + b + c) / K / batch, w / K / batch, a / K / batch, b / K / batch, c / K / batch); }
        stop = 1; for (int i = 0; i < others; i++) pthread_join(t[i], NULL); }
}

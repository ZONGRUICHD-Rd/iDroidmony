// fill.c: a program with more code than the engine has room for its translations: a part of it runs again and again (what is on the screen), the rest once in a while. Whether everything still counts right, and how long the longest pause is
#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
enum { PAGES = 6, BITS = 16, WORDS = 16, HOT = 40, COLD = 3, ALL = 700, TURNS = 260, HANDS = 2 };
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
typedef uint64_t (*Fn)(uint64_t);
typedef struct { uint32_t *code; uint16_t (*add)[BITS]; } Hand;
// One bit of code: x += k; if (x & 1 << b) x ^= x >> 3; go on to the next, which is on the next page after the last one of a page
static void bit(Hand *h, int g, int p, int b, unsigned k) {
    uint32_t *w = h->code + ((size_t)g * PAGES + p) * 1024 + b * WORDS; int last = b == BITS - 1; h->add[g * PAGES + p][b] = (uint16_t)k;
    w[0] = 0x91000000u | (k & 0xfff) << 10; w[1] = 0x36000000u | (uint32_t)(b & 7) << 19 | 2 << 5; w[2] = 0xca400c00u; w[3] = last && p == PAGES - 1 ? 0xd65f03c0u : 0x14000000u | (uint32_t)(last ? 1024 - b * WORDS - 3 : WORDS - 3);
}
static uint64_t right(Hand *h, int g, uint64_t x) { for (int p = 0; p < PAGES; p++) for (int b = 0; b < BITS; b++) { x += h->add[g * PAGES + p][b] & 0xfff; if (x >> (b & 7) & 1) x ^= x >> 3; } return x; }
static double took[HANDS][TURNS]; static int wrong[HANDS];
static void *hand(void *me) {
    long n = (long)me; Hand h; size_t size = (size_t)ALL * PAGES * 4096; h.code = mmap(NULL, size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); h.add = calloc(ALL * PAGES, sizeof *h.add); uint32_t r = 7 + (uint32_t)n;
    for (int g = 0; g < ALL; g++) for (int p = 0; p < PAGES; p++) for (int b = 0; b < BITS; b++) { r = r * 1103515245 + 12345; bit(&h, g, p, b, r >> 16); } __builtin___clear_cache((char *)h.code, (char *)h.code + size);
#define RUN(g) { uint64_t x = r * 77ull + (g); if (((Fn)(h.code + (size_t)(g) * PAGES * 1024))(x) != right(&h, g, x)) wrong[n]++; }
    int cold = HOT; for (int t = 0; t < TURNS; t++) { double a = now(); r = r * 1103515245 + 12345; for (int g = 0; g < HOT; g++) RUN(g); for (int i = 0; i < COLD; i++) { RUN(cold); if (++cold == ALL) cold = HOT; } took[n][t] = now() - a;
        if (t % 5 == 4) { int g = (int)(r >> 8) % HOT, p = (int)(r >> 16) % PAGES, b = (int)(r >> 20) % BITS; bit(&h, g, p, b, r >> 12); uint32_t *w = h.code + ((size_t)g * PAGES + p) * 1024 + b * WORDS; __builtin___clear_cache((char *)w, (char *)(w + 4)); } } // code that changes
    return NULL;
}
static int less(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }
int main(void) {
    mkdir("/dev", 0755); mount("dev", "/dev", "devtmpfs", 0, NULL); setvbuf(stdout, NULL, _IONBF, 0); if (getpid() == 1 && !freopen("/dev/console", "w", stdout)) return 1; pthread_t t[HANDS]; double a = now(); for (long i = 0; i < HANDS; i++) pthread_create(&t[i], NULL, hand, (void *)i); for (int i = 0; i < HANDS; i++) pthread_join(t[i], NULL);
    double all = now() - a, s[HANDS * TURNS], sum = 0; memcpy(s, took, sizeof s); qsort(s, HANDS * TURNS, sizeof *s, less); int n = HANDS * TURNS; for (int i = 0; i < n; i++) sum += s[i]; printf("speed: fill: %d wrong; %.0f ms in all; a turn %.1f ms, in the middle %.1f, 1 of 20 over %.1f, 1 of 100 over %.1f, the longest %.1f\n", wrong[0] + wrong[1], all, sum / n, s[n / 2], s[n * 19 / 20], s[n * 99 / 100], s[n - 1]);
    if (getpid() == 1) { sync(); reboot(RB_POWER_OFF); } return 0;
}

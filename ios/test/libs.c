// libs.c: does runtime/libs.h give a library the same place in every program, and is nothing else wrong with what is there? A machine's first program: it starts Droidmony's runtime and, below that, itself PROGRAMS times. Each time it does what HarmonyOS' loader does: opens all libraries, shuffles them,
// takes room for each, maps it into that, gives back what is left, and calls its functions. The libraries are made here: functions that add numbers of their own, so a wrong one shows. With "each" it tells how long each program took.
//   /msh: build/msh    /libs and /init: this    on the kernel's command line: norandmaps, programs=N, random=1 (addresses may differ)
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/personality.h>
#include <sys/random.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
enum { LIBS = 60, FUNCTIONS = 400, WORDS = 12, EVEN = 256 << 10 };
static size_t length(int i) { return ((size_t)FUNCTIONS * WORDS * 4 + 4095 & ~4095ull) + (size_t)(i % 7) * 4096 * 9; } // some want the same room
static uint32_t number(int i, int f) { return (uint32_t)(i * 64 + f) & 4095; }
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
static void make(int i) { char p[99]; snprintf(p, 99, "/r/root/lib/lib%d.z.so", i); uint32_t *w = calloc(1, length(i)); for (int f = 0; f < FUNCTIONS; f++) { uint32_t *c = w + f * WORDS; for (int k = 0; k < WORDS - 1; k++) c[k] = k == 5 ? 0x34000040u /* cbz w0, two on */ : 0x11000000u | (k == 3 ? number(i, f) : 0) << 10; c[WORDS - 1] = 0xd65f03c0u; }
    int o = open(p, O_WRONLY | O_CREAT, 0755); if (write(o, w, length(i)) != (ssize_t)length(i)) puts("libs: no room"); close(o); free(w); }
static void *idle(void *x) { return x; }
/// What one program does. The places are told to the first through a pipe.
static int program(int out, unsigned seed) {
    int fd[LIBS], order[LIBS], wrong = 0; uint64_t at[LIBS]; srand(seed); for (int i = 0; i < LIBS; i++) { char p[99]; snprintf(p, 99, "/lib/lib%d.z.so", i); fd[i] = open(p, O_RDONLY | O_CLOEXEC); if (fd[i] < 0) wrong++; order[i] = i; void *h = mmap(NULL, 64, PROT_READ, MAP_PRIVATE | 0x40, fd[i], 0), *s = mmap(NULL, 5000, PROT_READ, MAP_PRIVATE, fd[i], 0), *d = mmap(NULL, 900, PROT_READ, MAP_PRIVATE, fd[i], 4096); // the head and the tables, each by itself
        if (h == MAP_FAILED || s == MAP_FAILED || d == MAP_FAILED || memcmp(h, s, 64) || munmap(h, 64) || munmap(s, 5000) || munmap(d, 900)) wrong++; if (i % 9 == 4) { int x = open(p, O_RDONLY | O_CLOEXEC); if (x < 0 || close(x)) wrong++; } } // that one was there already
    for (int i = 0; i < LIBS; i++) { size_t k; if (getrandom(&k, sizeof k, GRND_NONBLOCK) == -1) break; k %= LIBS; int t = order[i]; order[i] = order[k]; order[k] = t; } { uint64_t k = 0; if (getrandom(&k, sizeof k, GRND_NONBLOCK) != 8 || !k) wrong++; } char *other = mmap(NULL, (size_t)(rand() % 50 + 1) << 12, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); *other = 1;
    for (int q = 0; q < LIBS; q++) { int i = order[q]; size_t n = length(i), all = (n + EVEN - 1 & ~(size_t)(EVEN - 1)) + EVEN - 4096; char *a = mmap(NULL, all, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); if (a == MAP_FAILED) { wrong++; continue; } char *b = (char *)((uintptr_t)a + EVEN - 1 & ~(uintptr_t)(EVEN - 1));
        if (mmap(b, n, PROT_READ, MAP_PRIVATE | MAP_FIXED, fd[i], 0) != b || mprotect(b, n, PROT_READ | PROT_EXEC)) wrong++; if (b > a) munmap(a, (size_t)(b - a)); if (a + all > b + n) munmap(b + n, (size_t)(a + all - b - n)); close(fd[i]); at[i] = (uint64_t)(uintptr_t)b; }
    pthread_t t; if (pthread_create(&t, NULL, idle, NULL)) wrong++; else pthread_join(t, NULL);
    for (int i = 0; i < LIBS; i++) for (int f = 0; f < FUNCTIONS; f++) if (((uint32_t (*)(uint32_t))(uintptr_t)(at[i] + (uint64_t)f * WORDS * 4))(7) != 7 + number(i, f)) wrong++;
    if (write(out, at, sizeof at) != sizeof at) wrong++; return wrong > 99 ? 99 : wrong; }
int main(int argc, char **argv) {
    if (argc > 2 && !strcmp(argv[1], "in")) return program(atoi(argv[2]), (unsigned)atoi(argv[3])); setvbuf(stdout, NULL, _IONBF, 0);
    mkdir("/proc", 0755), mount("proc", "/proc", "proc", 0, NULL), mkdir("/dev", 0755), mount("dev", "/dev", "devtmpfs", 0, NULL); int c = open("/dev/console", O_RDWR); if (c >= 0) dup2(c, 1), dup2(c, 2); if (!getenv("random")) personality(ADDR_NO_RANDOMIZE); int programs = getenv("programs") ? atoi(getenv("programs")) : 30;
    mkdir("/r", 0755), mount("tmp", "/r", "tmpfs", 0, NULL), mkdir("/r/root", 0755), mkdir("/r/run", 0755), mkdir("/r/root/lib", 0755), mkdir("/r/root/data", 0755); for (int i = 0; i < LIBS; i++) make(i); { int f = open("/libs", O_RDONLY), o = open("/r/root/libs", O_WRONLY | O_CREAT, 0755); static char b[1 << 16]; ssize_t r; while ((r = read(f, b, sizeof b)) > 0) if (write(o, b, (size_t)r) != r) puts("libs: no copy"); close(o), close(f); }
    if (!fork()) { execl("/msh", "msh", "-d", "/r/root", NULL); _exit(9); } usleep(500000);
    static uint64_t at[400][LIBS]; int wrong = 0, same = 0, all = 0; double t0 = 0; if (programs > 400) programs = 400;
    for (int k = 0; k < programs; k++) { if (k == 2) t0 = now(); int p[2]; if (pipe(p)) break; pid_t q = fork(); if (!q) { char o[9], s[9]; snprintf(o, 9, "%d", p[1]), snprintf(s, 9, "%d", k + 1); execl("/msh", "msh", "/r/root", "/libs", "libs", "in", o, s, NULL); _exit(9); }
        close(p[1]); size_t n = 0; ssize_t r; while (n < sizeof at[k] && (r = read(p[0], (char *)at[k] + n, sizeof at[k] - n)) > 0) n += (size_t)r; close(p[0]); int s; waitpid(q, &s, 0); if (s || n != sizeof at[k]) { wrong++; printf("libs: program %d: %x, %zu bytes\n", k, s, n); }
        if (k > 1) for (int i = 0; i < LIBS; i++) all++, same += at[k][i] == at[1][i]; }
    printf("libs: %d programs, %d wrong; %d of %d libraries where the second program had them; %.1f ms each\n", programs, wrong, same, all, (now() - t0) / (programs - 2)); printf("libs: at %llx %llx %llx\n", (unsigned long long)at[1][0], (unsigned long long)at[1][1], (unsigned long long)at[1][2]); { pid_t q = fork(); if (!q) { execl("/msh", "msh", "-l", "/r/root", NULL); _exit(9); } waitpid(q, NULL, 0); } sync(); reboot(RB_POWER_OFF); return 0; }

// speed.c: how long the simplest things take that every program does: run once in a machine of the engine and once in the machine the engine itself runs in, it shows what the engine makes slower than the rest. The first program of a virtual machine with ios/guest's kernel, or any program there.
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/prctl.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e9 + t.tv_nsec; }
static volatile uint64_t sink; static uint8_t *big, *big2;
#define N(name) static void name(long n)
N(count) { uint64_t x = 1; for (long i = 0; i < n; i++) { x = x * 6364136223846793005ull + 1; x ^= x >> 7; } sink = x; }
static __attribute__((noinline)) uint64_t leaf(uint64_t x) { __asm__ volatile("" : "+r"(x)); return x + 1; }
static __attribute__((noinline)) uint64_t mid(uint64_t x) { return leaf(x) + leaf(x + 1); }
N(calls) { uint64_t x = 0; for (long i = 0; i < n; i++) x = mid(x); sink = x; }
typedef uint64_t (*Fn)(uint64_t); static uint64_t f0(uint64_t x) { return x + 1; } static uint64_t f1(uint64_t x) { return x * 3; } static uint64_t f2(uint64_t x) { return x ^ 5; } static uint64_t f3(uint64_t x) { return x - 7; }
static Fn volatile fns[4] = {f0, f1, f2, f3};
N(virtuals) { uint64_t x = 0; for (long i = 0; i < n; i++) x = fns[(x + (uint64_t)i) & 3](x); sink = x; }
N(load) { uint64_t x = 0, *p = (void *)big; for (long i = 0; i < n; i++) x += p[(i * 9) & 2047]; sink = x; }
N(store) { uint64_t *p = (void *)big2; for (long i = 0; i < n; i++) ((volatile uint64_t *)p)[(i * 9) & 2047] = (uint64_t)i; }
N(chase) { static uint32_t at; uint32_t *p = (void *)big; for (long i = 0; i < n; i++) at = p[at]; sink = at; }
N(fields) { struct S { uint64_t a, b, c, d; } *p = (void *)big2; for (long i = 0; i < n; i++) { struct S *s = &p[i & 1023]; s->a += s->b; s->c ^= s->a; s->d = s->c + 1; __asm__ volatile("" ::: "memory"); } }
N(copy64) { for (long i = 0; i < n; i++) { memcpy(big2 + (i & 63) * 64, big + (i & 63) * 64, 64); __asm__ volatile("" ::: "memory"); } }
N(copy4k) { for (long i = 0; i < n; i++) { memcpy(big2 + (i & 63) * 4096, big + (i & 63) * 4096, 4096); __asm__ volatile("" ::: "memory"); } }
N(copy1m) { for (long i = 0; i < n; i++) { memcpy(big2, big, 1 << 20); __asm__ volatile("" ::: "memory"); } }
N(clear4k) { for (long i = 0; i < n; i++) { memset(big2 + (i & 63) * 4096, 0, 4096); __asm__ volatile("" ::: "memory"); } }
N(bytes) { uint32_t h = 0; const uint8_t *p = big; for (long i = 0; i < n; i++) h = (h ^ p[i & 65535]) * 16777619; sink = h; }
N(blend) { uint8_t *d = big2, *s = big; for (long k = 0; k < n; k++) { for (int i = 0; i < 4096; i++) d[i] = (uint8_t)((d[i] * 200 + s[i] * 55) >> 8); __asm__ volatile("" ::: "memory"); } }
N(floats) { double x = 1; for (long i = 0; i < n; i++) x = x * 1.0000001 + 0.5; sink = (uint64_t)x; }
N(atomics) { static uint64_t v; for (long i = 0; i < n; i++) __atomic_fetch_add(&v, 1, __ATOMIC_SEQ_CST); }
N(locks) { static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER; for (long i = 0; i < n; i++) { pthread_mutex_lock(&m); sink++; pthread_mutex_unlock(&m); } }
N(clocks) { for (long i = 0; i < n; i++) now(); }
N(syscalls) { for (long i = 0; i < n; i++) syscall(SYS_getppid); }
N(mallocs) { void *p[16] = {0}; for (long i = 0; i < n; i++) { int k = i & 15; free(p[k]); p[k] = malloc(16 + (i * 37 & 511)); *(char *)p[k] = 1; } for (int i = 0; i < 16; i++) free(p[i]); }
N(faults) { for (long i = 0; i < n; i += 256) { char *p = mmap(NULL, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); for (int k = 0; k < 256; k++) p[k * 4096] = 1; munmap(p, 1 << 20); } }
static int pages; N(maps) { for (long i = 0; i < n; i++) { char *p = mmap(NULL, 1 << 16, PROT_READ, MAP_PRIVATE, pages, 0); for (int k = 0; k < 16; k++) sink += (uint8_t)p[k * 4096]; munmap(p, 1 << 16); } }
N(protects) { for (long i = 0; i < n; i++) { mprotect(big2, 4096, i & 1 ? PROT_READ | PROT_WRITE : PROT_READ); } mprotect(big2, 4096, PROT_READ | PROT_WRITE); }
N(reads) { static char b[4096]; for (long i = 0; i < n; i++) (void)!pread(pages, b, 4096, (i & 255) * 4096); }
N(forks) { for (long i = 0; i < n; i++) { pid_t p = fork(); if (!p) _exit(0); waitpid(p, NULL, 0); } }
N(execs) { for (long i = 0; i < n; i++) { pid_t p = fork(); if (!p) { execl("/proc/self/exe", "speed", "nothing", NULL); _exit(1); } waitpid(p, NULL, 0); } }
static int there[2], back[2], twin; static void bind_to(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c, &s); sched_setaffinity(0, sizeof s, &s); }
static pid_t partner(int cpu) { (void)!pipe(there); (void)!pipe(back); pid_t p = fork(); if (!p) { bind_to(cpu); uint64_t x; for (;;) { if (read(there[0], &x, 8) != 8) _exit(0); for (int i = 0; i < 64; i++) sink += big2[i * 4096]; (void)!write(back[1], &x, 8); } } twin = cpu; return p; }
N(pingpong) { uint64_t x = 1; for (long i = 0; i < n; i++) { (void)!write(there[1], &x, 8); (void)!read(back[0], &x, 8); for (int k = 0; k < 64; k++) sink += big[k * 4096]; } }
// code that has never run: as many functions as asked for, each run once
N(fresh) { static uint32_t salt; size_t len = 1 << 20; uint32_t *p = mmap(NULL, len, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); long done = 0; while (done < n) { long k = 0; for (; k < (long)(len / 64) && done < n; k++, done++) { uint32_t *f = p + k * 16; for (int i = 0; i < 12; i++) f[i] = 0x91000400u | (salt++ & 7) << 10; f[12] = 0xf94003e1u; /* ldr x1, [sp] */ f[13] = 0x8b010000u; f[14] = 0xca010000u; f[15] = 0xd65f03c0u; } __builtin___clear_cache((char *)p, (char *)(p + k * 16)); for (long i = 0; i < k; i++) sink += ((Fn)(p + i * 16))(1); } munmap(p, len); }
static struct { const char *name; void (*f)(long); int unit; } all[] = {{"count", count, 1}, {"calls", calls, 1}, {"virtual calls", virtuals, 1}, {"load", load, 1}, {"store", store, 1}, {"fields", fields, 1}, {"chase in 32 MB", chase, 1}, {"copy 64", copy64, 1}, {"copy 4 KB", copy4k, 1}, {"copy 1 MB", copy1m, 1}, {"clear 4 KB", clear4k, 1}, {"byte by byte", bytes, 1}, {"blend 4 KB", blend, 1}, {"floats", floats, 1}, {"atomic", atomics, 1}, {"lock", locks, 1}, {"clock", clocks, 1}, {"system call", syscalls, 1024}, {"malloc", mallocs, 4096}, {"page fault", faults, 256}, {"map a file", maps, 64}, {"protect", protects, 64}, {"read 4 KB", reads, 64}, {"fork", forks, 1}, {"exec", execs, 1}, {"new code", fresh, 16384}};
// the first run warms up; none is timed with fewer turns than `least`, in which what is done once would count too much
static double span = 4e6; /* span=NANOSECONDS on the kernel's command line: longer, for a profile */
static void time_it(const char *name, void (*f)(long), long least) { long n = least; double t, best = 0; f(n); for (;;) { double a = now(); f(n); t = now() - a; if (t > span || n > 1l << 40) break; n = t < span / 100 ? n * 16 : (long)(n * span * 1.25 / t) + 1; } n = (n + least - 1) / least * least; for (int i = 0; i < 3; i++) { double a = now(); f(n); t = (now() - a) / n; if (!i || t < best) best = t; } printf("speed: %s: %.2f\n", name, best); fflush(stdout); }
int main(int c, char **v) { if (c > 1 && !strcmp(v[1], "nothing")) return 0; int first = getpid() == 1; const char *only = getenv("only"); if (getenv("span")) span = atof(getenv("span")); /* only=NAME on the kernel's command line */ if (first) { mkdir("/proc", 0755); mkdir("/dev", 0755); mkdir("/tmp", 0755); mount("p", "/proc", "proc", 0, NULL); mount("d", "/dev", "devtmpfs", 0, NULL); mount("t", "/tmp", "tmpfs", 0, NULL); int f = open("/dev/console", O_RDWR); dup2(f, 1); dup2(f, 2); }
    big = mmap(NULL, 32 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); big2 = mmap(NULL, 2 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); memset(big2, 1, 2 << 20);
    { uint32_t *p = (void *)big, k = 32 << 18; for (uint32_t i = 0; i < k; i++) p[i] = i; uint32_t r = 1; for (uint32_t i = k - 1; i; i--) { r = r * 1664525u + 1013904223u; uint32_t j = (uint32_t)((uint64_t)r * i >> 32), t = p[i]; p[i] = p[j]; p[j] = t; } }
    pages = open("/tmp/pages", O_RDWR | O_CREAT, 0600); (void)!write(pages, big, 1 << 20); bind_to(0);
    for (size_t i = 0; i < sizeof all / sizeof *all; i++) if (!only || strstr(all[i].name, only)) time_it(all[i].name, all[i].f, all[i].unit);
    for (int k = 0; k < 2 && k < sysconf(_SC_NPROCESSORS_ONLN); k++) { if (only && !strstr("there and back", only)) break; pid_t p = partner(k); time_it(k ? "there and back, two processors" : "there and back, one processor", pingpong, 16); close(there[1]); close(back[0]); close(there[0]); close(back[1]); waitpid(p, NULL, WNOHANG); }
    printf("speed: end\n"); fflush(stdout); if (first) { sync(); reboot(RB_POWER_OFF); } return 0; }

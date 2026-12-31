// access.c: random loads and stores, close together on the same base register or not, across pages and on pages that are not there yet: what is in all registers and in memory afterwards. Run once in a machine of the engine and once in the machine the engine itself runs in, it must
// print the same. The first program of a virtual machine with ios/guest's kernel, or any program there.
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <unistd.h>
#define SPACE 0x20000000ul
#define CODE 0x30000000ul
#define SIZE (256 << 10)
static uint64_t state = 1; static uint32_t rnd(uint32_t n) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return (uint32_t)(state >> 20) % n; }
struct Regs { uint64_t x[32]; __uint128_t v[32]; uint64_t code, sp; } __attribute__((aligned(16)));
void go(struct Regs *r); // x0 stays r, x30 is where it goes back to, x31 here is sp
__asm__(".text\n.globl go\ngo: stp x29, x30, [sp, #-176]!\n stp x19, x20, [sp, #16]\n stp x21, x22, [sp, #32]\n stp x23, x24, [sp, #48]\n stp x25, x26, [sp, #64]\n stp x27, x28, [sp, #80]\n stp d8, d9, [sp, #96]\n stp d10, d11, [sp, #112]\n stp d12, d13, [sp, #128]\n stp d14, d15, [sp, #144]\n str x18, [sp, #160]\n mov x1, sp\n str x1, [x0, #776]\n"
        ".irp n,0,2,4,6,8,10,12,14,16,18,20,22,24,26,28,30\n .set m, \\n+1\n add x1, x0, #(256 + \\n * 16)\n ld1 {v0.16b}, [x1]\n .endr\n"
        "add x1, x0, #256\n ld1 {v0.16b-v3.16b}, [x1], #64\n ld1 {v4.16b-v7.16b}, [x1], #64\n ld1 {v8.16b-v11.16b}, [x1], #64\n ld1 {v12.16b-v15.16b}, [x1], #64\n ld1 {v16.16b-v19.16b}, [x1], #64\n ld1 {v20.16b-v23.16b}, [x1], #64\n ld1 {v24.16b-v27.16b}, [x1], #64\n ld1 {v28.16b-v31.16b}, [x1]\n"
        "ldr x1, [x0, #248]\n mov sp, x1\n ldr x30, [x0, #768]\n ldp x2, x3, [x0, #16]\n ldp x4, x5, [x0, #32]\n ldp x6, x7, [x0, #48]\n ldp x8, x9, [x0, #64]\n ldp x10, x11, [x0, #80]\n ldp x12, x13, [x0, #96]\n ldp x14, x15, [x0, #112]\n ldp x16, x17, [x0, #128]\n ldp x18, x19, [x0, #144]\n ldp x20, x21, [x0, #160]\n ldp x22, x23, [x0, #176]\n ldp x24, x25, [x0, #192]\n ldp x26, x27, [x0, #208]\n ldp x28, x29, [x0, #224]\n ldr x1, [x0, #8]\n blr x30\n"
        "stp x1, x2, [x0, #8]\n stp x3, x4, [x0, #24]\n stp x5, x6, [x0, #40]\n stp x7, x8, [x0, #56]\n stp x9, x10, [x0, #72]\n stp x11, x12, [x0, #88]\n stp x13, x14, [x0, #104]\n stp x15, x16, [x0, #120]\n stp x17, x18, [x0, #136]\n stp x19, x20, [x0, #152]\n stp x21, x22, [x0, #168]\n stp x23, x24, [x0, #184]\n stp x25, x26, [x0, #200]\n stp x27, x28, [x0, #216]\n str x29, [x0, #232]\n mov x1, sp\n str x1, [x0, #248]\n"
        "add x1, x0, #256\n st1 {v0.16b-v3.16b}, [x1], #64\n st1 {v4.16b-v7.16b}, [x1], #64\n st1 {v8.16b-v11.16b}, [x1], #64\n st1 {v12.16b-v15.16b}, [x1], #64\n st1 {v16.16b-v19.16b}, [x1], #64\n st1 {v20.16b-v23.16b}, [x1], #64\n st1 {v24.16b-v27.16b}, [x1], #64\n st1 {v28.16b-v31.16b}, [x1]\n"
        "ldr x1, [x0, #776]\n mov sp, x1\n ldr x18, [sp, #160]\n ldp d14, d15, [sp, #144]\n ldp d12, d13, [sp, #128]\n ldp d10, d11, [sp, #112]\n ldp d8, d9, [sp, #96]\n ldp x27, x28, [sp, #80]\n ldp x25, x26, [sp, #64]\n ldp x23, x24, [sp, #48]\n ldp x21, x22, [sp, #32]\n ldp x19, x20, [sp, #16]\n ldp x29, x30, [sp], #176\n ret\n");
static uint32_t *w; static void put(uint32_t i) { *w++ = i; }
static const uint8_t bases[4] = {1, 2, 3, 31}; static uint32_t base(void) { return bases[rnd(4)]; }
static uint32_t data(void) { static const uint8_t odd[5] = {6, 7, 15, 18, 28}; if (!rnd(3)) return odd[rnd(5)]; return 4 + rnd(26); } // 4 to 29
static void access1(void) { // one register
    uint32_t b = base(), vec = rnd(4) == 0, size = rnd(4), t = vec ? rnd(32) : data(), load = rnd(2), mode = rnd(6), big = vec && rnd(2); if (big) size = 0; uint32_t scale = big ? 4 : size, opc = big ? 2 | load : load; if (!vec && load && size < 3 && !rnd(3)) opc = size == 2 ? 2 : 2 | rnd(2); // sign-extending
    if (mode < 3) put(size << 30 | 0x39000000 | vec << 26 | opc << 22 | rnd((rnd(3) ? 256 : 4096) >> scale) << 10 | b << 5 | t); else { int32_t imm = (int32_t)rnd(512) - 256; if (mode > 3 && b == 31) imm &= ~15; put(size << 30 | 0x38000000 | vec << 26 | opc << 22 | ((uint32_t)imm & 511) << 12 | (mode == 3 ? 0u : mode == 4 ? 1u : 3u) << 10 | b << 5 | t); } }
static void access2(void) { // a pair
    uint32_t b = base(), vec = rnd(3) == 0, load = rnd(2), t = vec ? rnd(32) : data(), u = vec ? rnd(32) : data(), opc = vec ? rnd(3) : rnd(2) * 2, scale = vec ? 2 + opc : opc ? 3 : 2, mode = 1 + rnd(3); if (load && t == u) u = vec ? (t + 1) & 31 : t == 4 ? 5 : 4; int32_t imm = (int32_t)rnd(128) - 64; if (rnd(2)) imm /= 8; if (mode != 2 && b == 31) imm = imm * 16 >> scale << scale >> 4, imm = (imm << 4) >> scale;
    if (imm < -64 || imm > 63) imm = 0; put(opc << 30 | 0x28000000 | vec << 26 | mode << 23 | load << 22 | ((uint32_t)imm & 127) << 15 | u << 10 | b << 5 | t); }
static void other(void) { uint32_t b = bases[rnd(3)], d = data(), n = data(), m = data(); switch (rnd(14)) {
    case 0: case 1: put(0x8b000000 | m << 16 | n << 5 | d); break; case 2: put(0xca000000 | m << 16 | n << 5 | d); break; case 3: put(0x91000000 | (8 * rnd(16)) << 10 | b << 5 | b); break; case 4: put(0xd1000000 | (8 * rnd(16)) << 10 | b << 5 | b); break;
    case 5: put(0xaa0003e0 | (uint32_t)bases[rnd(3)] << 16 | b); break; case 6: put(0xd503201f); break; case 7: put(0x10000000 | rnd(1024) << 5 | d); break; case 8: put(0x92400000 | 63u << 16 | 9u << 10 | m << 5 | d); put(0xf8606800 | (rnd(2) << 22) | d << 16 | b << 5 | (d == n ? 4 : n)); break; // d = (m rotated) of 10 bits; the register form
    case 9: put(0x927cec00 | b << 5 | d); put(0xf8200000 | (m == 31 ? 4 : m) << 16 | d << 5 | (n == d ? (d == 4 ? 5 : 4) : n)); break; /* aligned; ldadd */ case 10: put(0x927cec00 | b << 5 | 16); put(0xc85f7c00 | 16 << 5 | 17); put(0x91000400 | 17 << 5 | 17); put(0xc8007c00 | 4 << 16 | 16 << 5 | 17); put(0x35000004 | (-3u & 0x7ffff) << 5); break; // ldxr, stxr until it succeeds
    case 11: put(0xeb00001f | m << 16 | n << 5); put(0x9a800000 | m << 16 | 11 << 12 | n << 5 | d); break; case 12: put(0x4c407000 | (uint32_t)bases[rnd(3)] << 5 | rnd(32)); break; /* ld1 */ case 13: put(0xd5033bbf); break; } }
static uint64_t sum(const void *p, size_t n, uint64_t h) { const uint64_t *q = p; for (size_t i = 0; i < n / 8; i++) h = (h ^ q[i]) * 0x9e3779b97f4a7c15ull, h ^= h >> 29; return h; }
static volatile int over; static void *unrest(void *a) { (void)a; while (!over) { char *p = mmap(NULL, 1 << 16, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); for (int i = 0; i < 16; i++) p[i * 4096] = 1; mprotect(p, 1 << 15, PROT_READ); munmap(p, 1 << 16); } return NULL; } // the other processor keeps telling this one to forget pages
int main(void) { int first = getpid() == 1; if (first) { mkdir("/dev", 0755); mkdir("/proc", 0755); mount("d", "/dev", "devtmpfs", 0, NULL); mount("p", "/proc", "proc", 0, NULL); int f = open("/dev/console", O_RDWR); dup2(f, 1); dup2(f, 2); }
    if (getenv("seed")) state = strtoull(getenv("seed"), NULL, 0); int rounds = getenv("rounds") ? atoi(getenv("rounds")) : 6000, all = getenv("all") != NULL; uint8_t *mem = mmap((void *)SPACE, SIZE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0); uint32_t *code = mmap((void *)CODE, 16 << 20, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0); static struct Regs r; uint64_t h = 1; w = code; pthread_t t; pthread_create(&t, NULL, unrest, NULL);
    for (int i = 0; i < rounds; i++) { if ((char *)w > (char *)code + (16 << 20) - 4096) w = code; uint32_t *at = w; int n = 4 + (int)rnd(44); for (int k = 0; k < n; k++) switch (rnd(8)) { case 0: case 1: case 2: access1(); break; case 3: case 4: case 5: access2(); break; default: other(); } put(0xd65f03c0); __builtin___clear_cache((char *)at, (char *)w);
        for (int k = 1; k < 30; k++) r.x[k] = (uint64_t)rnd(1 << 30) << 34 ^ rnd(1 << 30); for (int k = 0; k < 4; k++) { uint64_t p = SPACE + (SIZE >> 2) + rnd(SIZE >> 1); if (rnd(2)) p = (p & ~4095ull) + rnd(128) - 64; r.x[bases[k]] = k == 3 ? p & ~15ull : rnd(4) ? p & ~7ull : p; } for (int k = 0; k < 32; k++) r.v[k] = (__uint128_t)rnd(1 << 30) << 70 | rnd(1 << 30); r.code = (uint64_t)at;
        for (int k = 0; k < 3; k++) madvise(mem + 4096 * rnd(SIZE >> 12), 4096, MADV_DONTNEED); for (int k = 0; k < 3; k++) if (rnd(8) == 0) go(&(struct Regs){.code = (uint64_t)at, .x = {[1] = SPACE + (SIZE >> 1), [2] = SPACE + (SIZE >> 1), [3] = SPACE + (SIZE >> 1), [31] = SPACE + (SIZE >> 1)}}); go(&r); r.sp = 0; r.x[0] = r.x[30] = 0; h = sum(&r, sizeof r, h); if (all || i % 16 == 15) h = sum(mem, SIZE, h); if (all || i % 500 == 499) printf("access: %d %016lx\n", i + 1, (unsigned long)h); }
    over = 1; pthread_join(t, NULL); printf("access: end\n"); fflush(stdout); if (first) reboot(RB_POWER_OFF); return 0; }

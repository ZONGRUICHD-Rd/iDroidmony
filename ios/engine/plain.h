// plain.h: for code that runs while the guest's vector registers are in the processor (core/mmu.c, which engine.sh compiles without them): memset that does not touch them. The C library's own does, and then the guest's programs fall at random.
#pragma once
#include <stddef.h>
#include <stdint.h>
static inline void *dm_fill(void *p, int c, size_t n) { char *a = p, *e = a + n; uint64_t v = (uint8_t)c * 0x0101010101010101ull; for (; ((size_t)a & 15) && a < e; a++) __asm__("strb %w1, [%0]" ::"r"(a), "r"(v) : "memory"); for (; e - a >= 16; a += 16) __asm__("stp %1, %1, [%0]" ::"r"(a), "r"(v) : "memory"); for (; a < e; a++) __asm__("strb %w1, [%0]" ::"r"(a), "r"(v) : "memory"); return p; }
#define memset(p, c, n) dm_fill(p, c, n)

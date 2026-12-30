// jit.c: the engine's executable memory on Linux: one part of a file in memory, mapped twice (host/jit_region.c is Apple's way)
#include "jit_region.h"
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
int hv_jit_region_attach(HvJitRegion *r, void *rx, void *rw, size_t n) { memset(r, 0, sizeof *r); r->base = rx; r->rw_diff = (char *)rw - (char *)rx; r->capacity = n / 4; return 0; }
int hv_jit_region_open(HvJitRegion *r, size_t n) { int f = memfd_create("jit", 0); if (f < 0 || ftruncate(f, (off_t)n)) return -1; void *x = mmap(NULL, n, PROT_READ | PROT_EXEC, MAP_SHARED, f, 0), *w = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_SHARED, f, 0); close(f); return x == MAP_FAILED || w == MAP_FAILED ? -1 : hv_jit_region_attach(r, x, w, n); }
void hv_jit_region_close(HvJitRegion *r) { (void)r; }
void hv_jit_write(HvJitRegion *r, uint32_t *to, const void *src, size_t n) { uint32_t *w = (uint32_t *)((char *)to + r->rw_diff), v; if (n == 4) { memcpy(&v, src, 4); __atomic_store_n(w, v, __ATOMIC_RELEASE); } else memcpy(w, src, n); __builtin___clear_cache((char *)w, (char *)w + n); __builtin___clear_cache((char *)to, (char *)to + n); }
void hv_jit_finish(HvJitRegion *r, uint32_t *at, size_t words) { (void)r; if (at && words) __builtin___clear_cache((char *)at, (char *)(at + words)); }
uint32_t *hv_jit_reserve(HvJitRegion *r, size_t words) { words = (words + 1) & ~(size_t)1; size_t at = __atomic_fetch_add(&r->used, words, __ATOMIC_RELAXED), cap = r->limit && r->limit < r->capacity ? r->limit : r->capacity; return at + words > cap ? NULL : r->base + at; }
void hv_jit_reset(HvJitRegion *r) { r->used = 0; }

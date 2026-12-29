// gpu.c: the machine's display (virtio-gpu): pictures the guest has drawn itself.
#include "devices.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/uio.h>
enum { INFO = 0x100, CREATE, UNREF, SCANOUT, FLUSH, TRANSFER, ATTACH, DETACH, OK = 0x1100, OK_INFO, BAD = 0x1200, NO_ID = 0x1203, MOST = 256 };
typedef struct { uint32_t type, flags; uint64_t fence; uint32_t ctx, ring; } Head;
typedef struct { uint32_t x, y, w, h; } Rect;
typedef struct { uint32_t id, w, h; uint8_t *px; struct iovec *mem; uint32_t n; } Res;
struct DmGpu { HvVirtio v; uint32_t w, h; DmPicture show; void *me; Res res[MOST]; uint32_t scan; };
static Res *find(DmGpu *g, uint32_t id) { for (int i = 0; id && i < MOST; i++) if (g->res[i].id == id) return &g->res[i]; return NULL; }
static void forget(Res *r) { free(r->px); free(r->mem); memset(r, 0, sizeof *r); }
static void copy(Res *r, uint64_t at, uint8_t *to, size_t n) { for (uint32_t i = 0; i < r->n && n; i++) { if (at >= r->mem[i].iov_len) { at -= r->mem[i].iov_len; continue; } size_t k = r->mem[i].iov_len - at; if (k > n) k = n; memcpy(to, (uint8_t *)r->mem[i].iov_base + at, k); to += k, n -= k, at = 0; } }

static uint32_t answer(DmGpu *g, HvVirtqElem *e, uint8_t *out, uint32_t room) { HvVirtio *v = &g->v; Head h; Head *o = (Head *)out; memset(o, 0, sizeof *o); o->type = BAD; if (hv_virtq_read(v, e, 0, &h, sizeof h) != sizeof h) return sizeof *o; if (h.flags & 1) o->flags = 1, o->fence = h.fence, o->ctx = h.ctx; uint32_t len = sizeof *o; o->type = OK;
#define ASK(...) __VA_ARGS__ a; if (hv_virtq_read(v, e, sizeof h, &a, sizeof a) != sizeof a) { o->type = BAD; break; }
    switch (h.type) {
    case INFO: { uint32_t *p = (uint32_t *)(out + len); if (room < len + 16 * 24) break; memset(p, 0, 16 * 24); p[2] = g->w, p[3] = g->h, p[4] = 1; o->type = OK_INFO; len += 16 * 24; break; }
    case CREATE: { ASK(struct { uint32_t id, format, w, h; }) Res *r = find(g, 0); for (int i = 0; i < MOST && !r; i++) if (!g->res[i].id) r = &g->res[i]; if (!r || !a.id || find(g, a.id) || !a.w || !a.h || a.w > 8192 || a.h > 8192 || !(r->px = calloc(a.h, (size_t)a.w * 4))) { o->type = BAD; break; } r->id = a.id, r->w = a.w, r->h = a.h; break; }
    case UNREF: { ASK(uint32_t) Res *r = find(g, a); if (r) forget(r); if (g->scan == a) g->scan = 0; break; }
    case ATTACH: { ASK(struct { uint32_t id, n; }) Res *r = find(g, a.id); if (!r || a.n > 1 << 18) { o->type = NO_ID; break; } free(r->mem); r->n = 0; r->mem = calloc(a.n, sizeof *r->mem); for (uint32_t i = 0; i < a.n; i++) { struct { uint64_t at; uint32_t len, rest; } s; void *p; if (hv_virtq_read(v, e, (uint32_t)(sizeof h + 8 + 16 * i), &s, 16) != 16 || !(p = hv_phys_ptr(v->m, s.at, s.len))) { o->type = BAD; break; } r->mem[r->n++] = (struct iovec){p, s.len}; } break; }
    case DETACH: { ASK(uint32_t) Res *r = find(g, a); if (r) free(r->mem), r->mem = NULL, r->n = 0; break; }
    case SCANOUT: { ASK(struct { Rect r; uint32_t scan, id; }) if (!a.scan) g->scan = a.id; break; }
    case TRANSFER: { ASK(struct { Rect r; uint64_t at; uint32_t id, rest; }) Res *r = find(g, a.id); if (!r || a.r.x > r->w || a.r.w > r->w - a.r.x || a.r.y > r->h || a.r.h > r->h - a.r.y) { o->type = NO_ID; break; } size_t row = (size_t)r->w * 4; if (!a.r.x && a.r.w == r->w) copy(r, a.at, r->px + a.r.y * row, a.r.h * row); else for (uint32_t y = 0; y < a.r.h; y++) copy(r, a.at + y * row, r->px + (a.r.y + y) * row + 4 * (size_t)a.r.x, 4 * (size_t)a.r.w); break; }
    case FLUSH: { ASK(struct { Rect r; uint32_t id, rest; }) Res *r = find(g, a.id); if (r && a.id == g->scan && g->show) g->show(g->me, r->px, r->w, r->h, r->w * 4); break; }
    default: o->type = BAD; }
    return len; }
static void notify(HvVirtio *v, int q) { DmGpu *g = v->dev; static HvVirtqElem e; static _Alignas(8) uint8_t out[4096]; int any = 0; while (hv_virtq_pop(v, q, &e) > 0) { uint32_t n = q ? 0 : answer(g, &e, out, sizeof out); hv_virtq_push(v, q, &e, n ? hv_virtq_write(v, &e, 0, out, n) : 0); any = 1; } if (any) hv_virtio_interrupt(v); }
void dm_gpu_poll(DmGpu *g) { (void)g; }
DmGpu *dm_gpu(HvMachine *m, HvPcie *bus, uint32_t w, uint32_t h, DmPicture show, void *me) { DmGpu *g = calloc(1, sizeof *g); g->w = w, g->h = h, g->show = show, g->me = me; HvVirtio *v = &g->v; hv_virtio_init(v, m, 16, 0x038000, 2, 0); v->dev = g; v->notify = notify; uint32_t one = 1; memcpy(v->config + 8, &one, 4); v->config_len = 16; hv_pcie_attach(bus, &v->pci); return g; }

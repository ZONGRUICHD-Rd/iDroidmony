// gpu.c: the machine's graphics (virtio-gpu): pictures the guest has drawn itself, and, where there is a Vulkan driver, commands for the real graphics chip (Venus: the guest's Vulkan calls, which venus.c
// makes here in the same process). Pictures for the screen need not be copied: the guest sends a list of those that lie on it (protocol/layers.h), and the app has the chip put them together. What the guest and the chip share lies in a window of the machine's memory. Orders are carried out by threads of their own, so that no processor of the guest stands still for them: one for each program that draws, or a program for which the chip's driver makes a new pipeline would hold up the pictures of all the others.
#include "devices.h"
#include "venus.h"
#include "../../protocol/layers.h"
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/uio.h>
enum { INFO = 0x100, CREATE, UNREF, SCANOUT, FLUSH, TRANSFER, ATTACH, DETACH, CAPSET_INFO, CAPSET, EDID, UUID, BLOB, SCANOUT_BLOB, NEW_CONTEXT = 0x200, END_CONTEXT, TAKE, LEAVE, CREATE_3D, TO_HOST_3D, FROM_HOST_3D, SUBMIT, MAP, UNMAP, OK = 0x1100, OK_INFO, OK_CAPSET_INFO, OK_CAPSET, OK_MAP = 0x1106, BAD = 0x1200, NO_ID = 0x1203, HASH = 1024, TURNS = 4096, LANES = 256, NOTIFY_RING = 190 /* Venus: there is work in a ring */ };
typedef struct { uint32_t type, flags; uint64_t fence; uint32_t ctx; uint8_t ring, rest[3]; } Head; // flags: 1 there is a fence, 2 it belongs to a row of its context
typedef struct { uint32_t x, y, w, h; } Rect;
typedef struct Res { struct Res *next; uint32_t id, w, h, row; uint8_t *px; int blob, m; uint32_t how, ctx; uint64_t at, size; struct iovec *mem; uint32_t n; } Res; // a blob's memory and its place in the window: at, size (0: none)
typedef struct Wait { struct Wait *next; HvVirtqElem e; uint32_t ctx, ring, n; uint64_t fence; } Wait; // orders whose answer waits until the chip is done
typedef struct Frame { struct Frame *next; uint64_t n, fence; uint32_t ctx, ring; int waits, some, m[DM_LAYERS_MOST]; } Frame; // a list the app has got: its pictures' memory, and whose fence says that those before are free
typedef struct Order { struct Order *next, *after; HvVirtqElem e; Head h; void *list; uint32_t bytes; int over, turns; uint16_t slot[DM_LAYERS_MOST + 1]; uint32_t turn[DM_LAYERS_MOST + 1], n; } Order;
typedef struct Lane { Order *first, **end; int busy; struct Lane *next; } Lane; // what one program has ordered, in its order
struct DmGpu { HvVirtio v; uint32_t w, h; DmPicture show; DmLayers layers; void *me; Res *res[HASH]; uint32_t scan; uint64_t scan_at; int venus, chip; /* memory that both sides see; and a Vulkan driver */ uint8_t *window; int laid; pthread_t t; pthread_mutex_t mu, wm; pthread_cond_t some; int work; Wait *waits; Frame *frames; uint64_t number; pthread_mutex_t rm, tm, lm; pthread_cond_t turned, ready; uint32_t given[TURNS], now[TURNS]; uint8_t last[TURNS]; int waiting; Lane lane[LANES], *todo, **todo_end; int left, idle; Order *fenced, **fenced_end; size_t window_size; };
#define PAGE 0x4000ull // of an iPhone
#define WINDOW (g->window_size)
/// What a resource holds belongs to the order whose turn it is (turns()); only the table itself is everybody's.
static Res *look(DmGpu *g, uint32_t id) { Res *r = id ? g->res[id % HASH] : NULL; while (r && r->id != id) r = r->next; return r; }
static Res *find(DmGpu *g, uint32_t id) { pthread_mutex_lock(&g->rm); Res *r = look(g, id); pthread_mutex_unlock(&g->rm); return r; }
static Res *add(DmGpu *g, uint32_t id) { pthread_mutex_lock(&g->rm); Res *r = id && !look(g, id) ? calloc(1, sizeof *r) : NULL; if (r) r->id = id, r->m = -1, r->next = g->res[id % HASH], g->res[id % HASH] = r; pthread_mutex_unlock(&g->rm); return r; }
static void end_waits(DmGpu *g, uint32_t ctx);
static void unmap(DmGpu *g, Res *r) { if (r->size) mmap(g->window + r->at, r->size, PROT_READ | PROT_WRITE, MAP_FIXED | MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0); r->size = 0; }
static void forget(DmGpu *g, uint32_t id) { Res *r = NULL; pthread_mutex_lock(&g->rm); for (Res **p = &g->res[id % HASH]; *p; p = &(*p)->next) if ((*p)->id == id) { r = *p; *p = r->next; break; } pthread_mutex_unlock(&g->rm); if (!r) return; unmap(g, r); if (r->blob && r->m >= 0) dm_mem_done(r->m); free(r->px); free(r->mem); free(r); }
static void copy(Res *r, uint64_t at, uint8_t *to, size_t n) { for (uint32_t i = 0; i < r->n && n; i++) { if (at >= r->mem[i].iov_len) { at -= r->mem[i].iov_len; continue; } size_t k = r->mem[i].iov_len - at; if (k > n) k = n; memcpy(to, (uint8_t *)r->mem[i].iov_base + at, k); to += k, n -= k, at = 0; } }
/// The window becomes memory of the machine once Linux has given it an address.
static int lay(DmGpu *g) { hv_dev_lock(g->v.m); uint64_t at = !g->laid && hv_pci_mem_enabled(&g->v.pci) ? hv_pci_bar_addr(&g->v.pci, 2) : 0; if (at) g->laid = !hv_machine_add_ram(g->v.m, at, WINDOW, g->window, 0); int k = g->laid; hv_dev_unlock(g->v.m); return k; }
static int pieces(DmGpu *g, HvVirtqElem *e, uint32_t from, uint32_t n, Res *r) { free(r->mem); r->n = 0; if (n > 1 << 18 || !(r->mem = calloc(n ? n : 1, sizeof *r->mem))) return 0; for (uint32_t i = 0; i < n; i++) { struct { uint64_t at; uint32_t len, rest; } s; void *p; if (hv_virtq_read(&g->v, e, from + 16 * i, &s, 16) != 16 || !(p = hv_phys_ptr(g->v.m, s.at, s.len))) return 0; r->mem[r->n++] = (struct iovec){p, s.len}; } return 1; }

/// A list of pictures for the screen: they are held until dm_gpu_shown. NULL: there is something wrong with it.
static Frame *listed(DmGpu *g, const DmShownList *s, uint32_t bytes, DmLayer *l) {
    if (!g->layers || bytes < DM_LAYERS_HEAD || s->version != 1 || !s->width || !s->height || s->n > DM_LAYERS_MOST || bytes < DM_LAYERS_HEAD + s->n * sizeof *s->l) return NULL; Frame *f = calloc(1, sizeof *f); if (!f) return NULL;
    for (uint32_t i = 0; i < s->n; i++) { const DmShownLayer *a = &s->l[i]; DmLayer *o = &l[i]; memset(o, 0, sizeof *o); o->row = a->row, o->format = a->format, o->flags = a->flags, o->color = a->color, o->alpha = a->alpha; memcpy(o->dst, a->dst, 16); memcpy(o->crop, a->crop, 16); if (a->flags & 1) continue;
        Res *r = find(g, a->id); if (!r || !r->blob || r->m < 0) { while (f->some) dm_mem_done(f->m[--f->some]); free(f); return NULL; } f->m[f->some++] = dm_mem_again(r->m); o->at = dm_mem_at(r->m), o->size = dm_mem_size(r->m), o->key = dm_mem_key(r->m); }
    return f; }

static uint32_t answer(DmGpu *g, Order *w, uint8_t *out, uint32_t room, Frame **frame, DmLayer *l) {
    HvVirtio *v = &g->v; HvVirtqElem *e = &w->e; Head h = w->h; Head *o = (Head *)out; memset(o, 0, sizeof *o); o->type = BAD; if (!h.type) return sizeof *o;
    if (h.flags & 1) o->flags = h.flags & 3, o->fence = h.fence, o->ctx = h.ctx, o->ring = h.ring; uint32_t len = sizeof *o; o->type = OK;
#define ASK(...) __VA_ARGS__ a; if (hv_virtq_read(v, e, sizeof h, &a, sizeof a) != sizeof a) { o->type = BAD; break; }
#define NEED(x, why) if (!(x)) { o->type = why; break; }
    if (!g->venus && h.type >= NEW_CONTEXT) { o->type = BAD; return len; }
    switch (h.type) {
    case INFO: { uint32_t *p = (uint32_t *)(out + len); memset(p, 0, 16 * 24); p[2] = g->w, p[3] = g->h, p[4] = 1; o->type = OK_INFO; len += 16 * 24; break; }
    case CREATE: { ASK(struct { uint32_t id, format, w, h; }) NEED(a.w && a.h && a.w <= 8192 && a.h <= 8192, BAD) Res *r = add(g, a.id); NEED(r, NO_ID) r->w = a.w, r->h = a.h, r->row = a.w * 4; if (!(r->px = calloc(a.h, r->row))) { forget(g, a.id); o->type = BAD; } break; }
    case UNREF: { ASK(uint32_t) if (g->scan == a) g->scan = 0; forget(g, a); break; }
    case ATTACH: { ASK(struct { uint32_t id, n; }) Res *r = find(g, a.id); NEED(r && !r->blob, NO_ID) if (!pieces(g, e, sizeof h + 8, a.n, r)) o->type = BAD; break; }
    case DETACH: { ASK(uint32_t) Res *r = find(g, a); if (r && !r->blob) free(r->mem), r->mem = NULL, r->n = 0; break; }
    case SCANOUT: { ASK(struct { Rect r; uint32_t scan, id; }) if (!a.scan) g->scan = a.id, g->scan_at = 0; break; }
    case TRANSFER: { ASK(struct { Rect r; uint64_t at; uint32_t id, rest; }) Res *r = find(g, a.id); NEED(r && r->px && a.r.x <= r->w && a.r.w <= r->w - a.r.x && a.r.y <= r->h && a.r.h <= r->h - a.r.y, NO_ID) size_t row = r->row; if (!a.r.x && a.r.w == r->w) copy(r, a.at, r->px + a.r.y * row, a.r.h * row); else for (uint32_t y = 0; y < a.r.h; y++) copy(r, a.at + y * row, r->px + (a.r.y + y) * row + 4 * (size_t)a.r.x, 4 * (size_t)a.r.w); break; }
    case FLUSH: { ASK(struct { Rect r; uint32_t id, rest; }) Res *r = find(g, a.id); if (!r || a.id != g->scan || !g->show) break; if (r->px) g->show(g->me, r->px, r->w, r->h, r->row); else if (r->size && r->h && g->scan_at + (uint64_t)r->row * r->h <= r->size) g->show(g->me, g->window + r->at + g->scan_at, r->w, r->h, r->row); break; }
    case CAPSET_INFO: { ASK(struct { uint32_t i, rest; }) uint32_t *p = (uint32_t *)(out + len); memset(p, 0, 16); NEED(g->venus && !a.i, BAD) p[0] = VENUS, p[2] = dm_venus_abilities(NULL); /* without a driver nobody asks what they are, but only what is named here can be asked for memory */ o->type = OK_CAPSET_INFO; len += 16; break; }
    case CAPSET: { ASK(struct { uint32_t id, version; }) NEED(g->venus && a.id == VENUS && len + dm_venus_abilities(NULL) <= room, BAD) if (g->chip) len += dm_venus_abilities(out + len); else memset(out + len, 0, dm_venus_abilities(NULL)), len += dm_venus_abilities(NULL); o->type = OK_CAPSET; break; }
    case BLOB: { ASK(struct { uint32_t id, mem, flags, n; uint64_t blob, size; }) NEED(g->venus && a.size && a.mem == 2 && (g->chip || !a.blob), BAD) Res *r = add(g, a.id); NEED(r, NO_ID) int m = dm_venus_memory(h.ctx, a.id, a.blob, a.size, a.flags, &r->how); if (m < 0) { fprintf(stderr, "graphics: no memory of %llu bytes (%llu)\n", (unsigned long long)a.size, (unsigned long long)a.blob); forget(g, a.id); o->type = BAD; } else { pthread_mutex_lock(&g->rm); r->blob = 1; r->m = m; r->ctx = a.blob ? h.ctx : 0; pthread_mutex_unlock(&g->rm); } break; }
    case SCANOUT_BLOB: { ASK(struct { Rect r; uint32_t scan, id, w, h, format, rest, rows[4], at[4]; }) Res *r = find(g, a.id); if (a.scan) break; g->scan = a.id, g->scan_at = a.at[0]; if (r) r->w = a.w, r->h = a.h, r->row = a.rows[0]; break; }
    case NEW_CONTEXT: { struct { uint32_t n, kind; char name[64]; } a; memset(&a, 0, sizeof a); hv_virtq_read(v, e, sizeof h, &a, sizeof a); a.name[63] = 0; if ((a.kind & 0xff) != VENUS || !g->chip) break; /* the kernel makes one for whoever opens the card */ if (dm_venus_context(h.ctx, a.name)) fprintf(stderr, "graphics: no context for %s\n", a.name), o->type = BAD; break; }
    case END_CONTEXT: if (g->chip) dm_venus_end(h.ctx); end_waits(g, h.ctx); break;
    case TAKE: { ASK(uint32_t) Res *r = find(g, a); if (g->chip && r && r->blob && r->ctx != h.ctx) dm_venus_take(h.ctx, a, r->m); break; }
    case LEAVE: { ASK(uint32_t) if (g->chip) dm_venus_leave(h.ctx, a); break; }
    case SUBMIT: { if (w->list) { if (!(*frame = listed(g, w->list, w->bytes, l))) o->type = BAD; break; } ASK(struct { uint32_t n, rest; }) NEED(a.n <= 64u << 20, BAD) if (!a.n) break; static __thread void *words; static __thread size_t most; if (a.n > most) { free(words); most = (a.n + 0xffffull) & ~0xffffull; if (!(words = aligned_alloc(64, most))) { most = 0; o->type = BAD; break; } }
        if (hv_virtq_read(v, e, sizeof h + 8, words, a.n) != a.n || !g->chip || dm_venus_submit(h.ctx, words, a.n)) o->type = BAD; if (most > 1 << 20) free(words), words = NULL, most = 0; break; }
    case MAP: { ASK(struct { uint32_t id, rest; uint64_t at; }) Res *r = find(g, a.id); NEED(r && r->blob, NO_ID) size_t size = dm_mem_size(r->m); NEED(!(a.at & (PAGE - 1)) && a.at < WINDOW && size <= WINDOW - a.at && lay(g), BAD) if (r->size) unmap(g, r); NEED(!dm_mem_show(r->m, g->window + a.at, size), BAD) r->at = a.at, r->size = size; uint32_t *how = (uint32_t *)(out + len); how[0] = r->how & 15, how[1] = 0; o->type = OK_MAP; len += 8; break; }
    case UNMAP: { ASK(uint32_t) Res *r = find(g, a); if (r) unmap(g, r); break; }
    default: o->type = BAD; }
    if (o->type >= BAD) { static int said; if (said++ < 20) fprintf(stderr, "graphics: order %x: %x\n", h.type, o->type); }
    return len; }

static void done(DmGpu *g, int q, const HvVirtqElem *e, uint32_t n) { hv_dev_lock(g->v.m); hv_virtq_push(&g->v, q, e, n); if (!hv_virtq_quiet(&g->v, q)) hv_virtio_interrupt(&g->v); hv_dev_unlock(g->v.m); }
/// The chip has come to a fence (one of its threads tells).
static void reached(void *me, uint32_t ctx, uint32_t ring, uint64_t fence) { DmGpu *g = me; Wait *l = NULL, **end = &l; pthread_mutex_lock(&g->wm); for (Wait **p = &g->waits; *p;) if ((*p)->ctx == ctx && (*p)->ring == ring && (*p)->fence <= fence) { Wait *w = *p; *p = w->next; w->next = NULL; *end = w; end = &w->next; } else p = &(*p)->next; pthread_mutex_unlock(&g->wm); while (l) { Wait *w = l; l = w->next; done(g, 0, &w->e, w->n); free(w); } }
static void end_waits(DmGpu *g, uint32_t ctx) { Wait *l = NULL, **end = &l; pthread_mutex_lock(&g->wm); for (Wait **p = &g->waits; *p;) if ((*p)->ctx == ctx) { Wait *w = *p; *p = w->next; w->next = NULL; *end = w; end = &w->next; } else p = &(*p)->next; pthread_mutex_unlock(&g->wm); while (l) { Wait *w = l; l = w->next; done(g, 0, &w->e, w->n); free(w); } }
/// The app has a frame on the screen, and the chip reads no picture of those before any more.
/// For dm_shared: one hold on the memory more, for good, so that it is there whatever the guest does.
void *dm_gpu_shared(DmGpu *g, uint32_t id, size_t *size) { int m; return dm_gpu_borrow(g, id, size, &m); }
void *dm_gpu_borrow(DmGpu *g, uint32_t id, size_t *size, int *hold) { pthread_mutex_lock(&g->rm); Res *r = look(g, id); int m = r && r->blob && r->m >= 0 ? dm_mem_again(r->m) : -1; pthread_mutex_unlock(&g->rm); *hold = m; if (m < 0) return NULL; *size = dm_mem_size(m); return dm_mem_at(m); }
void dm_gpu_shown(DmGpu *g, uint64_t frame, int kept) {
    Frame *l = NULL; pthread_mutex_lock(&g->wm); for (Frame **p = &g->frames; *p;) { Frame *f = *p; if (f->n > frame) { p = &f->next; continue; } if (f->n == frame && kept) { if (f->waits) { f->waits = 0; uint32_t c = f->ctx, r = f->ring; uint64_t w = f->fence; pthread_mutex_unlock(&g->wm); reached(g, c, r, w); pthread_mutex_lock(&g->wm); p = &g->frames; continue; } p = &f->next; continue; } *p = f->next; f->next = l; l = f; } pthread_mutex_unlock(&g->wm);
    while (l) { Frame *f = l; l = f->next; if (f->waits) reached(g, f->ctx, f->ring, f->fence); while (f->some) dm_mem_done(f->m[--f->some]); free(f); } }
static void give(DmGpu *g, Frame *f, const DmLayer *l, const DmShownList *s) { pthread_mutex_lock(&g->wm); uint64_t n = f->n = ++g->number; f->next = g->frames; g->frames = f; pthread_mutex_unlock(&g->wm); g->layers(g->me, n, l, s->n, s->width, s->height); }
/// The kernel of the machine takes the fence of an order that belongs to no row (flags 1) as a sign that all such orders before it are done, too: they are answered in the order in which they came.
static void answered(DmGpu *g, Order *w) {
    if ((w->h.flags & 3) != 1) { done(g, 0, &w->e, w->n); free(w); return; }
    pthread_mutex_lock(&g->wm); w->over = 1; Order *l = g->fenced, *q = l, *end = NULL; while (q && q->over) end = q, q = q->after; if (end) { end->after = NULL; g->fenced = q; if (!q) g->fenced_end = &g->fenced; } else l = NULL; pthread_mutex_unlock(&g->wm);
    while (l) { Order *o = l; l = o->after; done(g, 0, &o->e, o->n); free(o); } }
/// Carries out one order, whose turn has come, and has done with it.
static void carry(DmGpu *g, Order *w) {
    _Alignas(8) uint8_t out[4096]; Frame *f = NULL; DmLayer l[DM_LAYERS_MOST]; Head h = w->h; void *list = w->list; int row = (h.flags & 3) == 3; uint32_t n = answer(g, w, out, sizeof out, &f, l); w->n = hv_virtq_write(&g->v, &w->e, 0, out, n);
    if (w->turns) { pthread_mutex_lock(&g->tm); for (int i = 0; i < w->turns; i++) g->now[w->slot[i]]++; if (g->waiting) pthread_cond_broadcast(&g->turned); pthread_mutex_unlock(&g->tm); }
    if (!g->venus || !row || ((Head *)out)->type >= BAD || (!f && !g->chip)) { answered(g, w); if (f) give(g, f, l, list); free(list); return; }
    Wait *t = malloc(sizeof *t); t->e = w->e, t->ctx = h.ctx, t->ring = h.ring, t->fence = h.fence, t->n = w->n, t->next = NULL; pthread_mutex_lock(&g->wm); Wait **p = &g->waits; while (*p) p = &(*p)->next; *p = t; pthread_mutex_unlock(&g->wm);
    if (f) { f->ctx = h.ctx, f->ring = h.ring, f->fence = h.fence, f->waits = 1; give(g, f, l, list); } else if (dm_venus_fence(h.ctx, h.ring, h.fence)) reached(g, h.ctx, h.ring, h.fence); free(list); free(w); }
static void urgent(const char *name) {
#ifdef __APPLE__
    pthread_setname_np(name); pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#else
    (void)name;
#endif
}
static int early(DmGpu *g, const Order *w) { for (int i = 0; i < w->turns; i++) if (g->now[w->slot[i]] != w->turn[i]) return 1; return 0; }
static void *worker(void *me) { DmGpu *g = me; urgent("graphics program"); pthread_mutex_lock(&g->lm); for (;;) {
        while (!g->todo) { g->idle++; pthread_cond_wait(&g->ready, &g->lm); g->idle--; } Lane *a = g->todo; g->todo = a->next; g->left--; if (!g->todo) g->todo_end = &g->todo;
        while (a->first) { Order *w = a->first; a->first = w->next; if (!a->first) a->end = &a->first; pthread_mutex_unlock(&g->lm);
            if (w->turns) { pthread_mutex_lock(&g->tm); g->waiting++; while (early(g, w)) pthread_cond_wait(&g->turned, &g->tm); g->waiting--; pthread_mutex_unlock(&g->tm); } carry(g, w); pthread_mutex_lock(&g->lm); }
        a->busy = 0; } return NULL; }
/// Each order that names a resource draws a number for it. Orders for the same one are carried out in the order in which they came, whoever does it; so nobody ever waits for a later one, and they can not wait for each other in a circle.
static void turns(DmGpu *g, Order *w, uint32_t id) { if (!id) return; uint16_t k = id % TURNS; for (int i = 0; i < w->turns; i++) if (w->slot[i] == k) return; w->slot[w->turns] = k; w->turn[w->turns++] = g->given[k]++; }
/// Reads the orders. What can not take long is done at once; what a program wants of the chip goes to its lane, and so does what has to wait for an order there.
static void *orders(void *me) { DmGpu *g = me; HvVirtio *v = &g->v; urgent("graphics"); Order *w = NULL;
    for (;;) { if (!w) w = malloc(sizeof *w); hv_dev_lock(v->m); int k = hv_virtq_pop(v, 0, &w->e); hv_dev_unlock(v->m); if (!k) { pthread_mutex_lock(&g->mu); while (!g->work) pthread_cond_wait(&g->some, &g->mu); g->work = 0; pthread_mutex_unlock(&g->mu); continue; } if (k < 0) { done(g, 0, &w->e, 0); continue; }
        w->next = w->after = NULL, w->list = NULL, w->bytes = 0, w->over = w->turns = 0, w->n = 0; if (hv_virtq_read(v, &w->e, 0, &w->h, sizeof w->h) != sizeof w->h) memset(&w->h, 0, sizeof w->h); int lane = -1, quick = 0; uint32_t at = 0; if (!g->venus && w->h.type >= NEW_CONTEXT) w->h.type = 1; // it is refused
        switch (w->h.type) { case TAKE: quick = 1; /* falls through */ case LEAVE: lane = w->h.ctx % LANES; /* falls through */ case CREATE: case UNREF: case ATTACH: case DETACH: case MAP: case UNMAP: at = 24; break; case FLUSH: at = 40; break; case SCANOUT: case SCANOUT_BLOB: at = 44; break; case TRANSFER: at = 48; break; case NEW_CONTEXT: case END_CONTEXT: lane = w->h.ctx % LANES; break;
        case BLOB: { uint64_t blob = 0; hv_virtq_read(v, &w->e, 40, &blob, 8); if (blob) lane = w->h.ctx % LANES; at = 24; break; }
        case SUBMIT: { uint32_t a[4] = {0}; lane = w->h.ctx % LANES; uint32_t got = hv_virtq_read(v, &w->e, sizeof(Head), a, sizeof a); if (got < 12) break; quick = (a[2] == NOTIFY_RING && a[0] <= 32 && !(w->h.flags & 2));
            if (a[2] == DM_LAYERS && a[0] >= DM_LAYERS_HEAD && a[0] <= sizeof(DmShownList) && (w->list = calloc(1, sizeof(DmShownList)))) { DmShownList *s = w->list; w->bytes = hv_virtq_read(v, &w->e, sizeof(Head) + 8, s, a[0]); quick = 1; for (uint32_t i = 0; i < s->n && i < DM_LAYERS_MOST; i++) if (!(s->l[i].flags & 1)) turns(g, w, s->l[i].id); } break; } }
        if (at) { uint32_t id = 0; if (hv_virtq_read(v, &w->e, at, &id, 4) == 4) turns(g, w, id); } if ((w->h.flags & 3) == 1 && w->h.type) { pthread_mutex_lock(&g->wm); *g->fenced_end = w; g->fenced_end = &w->after; pthread_mutex_unlock(&g->wm); }
        int late = 0; if (w->turns) { pthread_mutex_lock(&g->tm); late = early(g, w); if (late && lane < 0) for (int i = 0; i < w->turns; i++) if (g->now[w->slot[i]] != w->turn[i]) lane = g->last[w->slot[i]]; pthread_mutex_unlock(&g->tm); }
        if (lane < 0) { carry(g, w); w = NULL; continue; } Lane *a = &g->lane[lane]; pthread_mutex_lock(&g->lm); if (quick && !late && !a->busy) { pthread_mutex_unlock(&g->lm); carry(g, w); w = NULL; continue; } // nobody else puts something into a lane
        for (int i = 0; i < w->turns; i++) g->last[w->slot[i]] = (uint8_t)lane; *a->end = w; a->end = &w->next; w = NULL; if (!a->busy) { a->busy = 1; a->next = NULL; *g->todo_end = a; g->todo_end = &a->next; if (++g->left > g->idle) { pthread_t t; pthread_attr_t b; pthread_attr_init(&b); pthread_attr_setstacksize(&b, 1u << 20); if (pthread_create(&t, &b, worker, g)) fprintf(stderr, "graphics: no thread\n"); else pthread_detach(t); pthread_attr_destroy(&b); } else pthread_cond_signal(&g->ready); } pthread_mutex_unlock(&g->lm); } return NULL; }
static void notify(HvVirtio *v, int q) { DmGpu *g = v->dev; if (q) { static HvVirtqElem e; int any = 0; while (hv_virtq_pop(v, q, &e) > 0) hv_virtq_push(v, q, &e, 0), any = 1; if (any) hv_virtio_interrupt(v); return; } pthread_mutex_lock(&g->mu); g->work = 1; pthread_cond_signal(&g->some); pthread_mutex_unlock(&g->mu); }
DmGpu *dm_gpu(HvMachine *m, HvPcie *bus, uint32_t w, uint32_t h, DmPicture show, DmLayers layers, void *me, int venus) {
    DmGpu *g = calloc(1, sizeof *g); g->w = w, g->h = h, g->show = show, g->layers = layers, g->me = me; pthread_mutex_init(&g->mu, NULL); pthread_mutex_init(&g->wm, NULL); pthread_cond_init(&g->some, NULL); pthread_mutex_init(&g->rm, NULL); pthread_mutex_init(&g->tm, NULL); pthread_mutex_init(&g->lm, NULL); pthread_cond_init(&g->turned, NULL); pthread_cond_init(&g->ready, NULL); g->todo_end = &g->todo; g->fenced_end = &g->fenced; for (int i = 0; i < LANES; i++) g->lane[i].end = &g->lane[i].first; g->chip = venus && dm_venus(g, reached); if (g->chip || layers) { void *p = MAP_FAILED; for (WINDOW = 4096ull << 20; p == MAP_FAILED && WINDOW >= 1024ull << 20; ) if ((p = mmap(NULL, WINDOW + PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0)) == MAP_FAILED) WINDOW /= 2; /* only addresses: iOS gives some apps few */ if (p != MAP_FAILED) g->window = (uint8_t *)(((uintptr_t)p + PAGE - 1) & ~(PAGE - 1)), g->venus = 1; else g->chip = 0, fprintf(stderr, "graphics: no room for the window\n"); }
    HvVirtio *v = &g->v; hv_virtio_init(v, m, 16, 0x038000, 2, g->venus ? 1 | 1 << 3 | 1 << 4 : 0); v->dev = g; v->notify = notify; uint32_t c[4] = {0, 0, 1, (uint32_t)g->venus}; memcpy(v->config, c, 16); v->config_len = 16;
    if (g->venus) { hv_pci_add_bar_flags(&v->pci, 2, WINDOW, 1, 1); uint8_t *p = v->pci.config; uint32_t n[5] = {0, (uint32_t)WINDOW, 0, (uint32_t)(WINDOW >> 32), 0}; p[0x71] = 0x88; p[0x88] = 9, p[0x89] = 0, p[0x8a] = 24, p[0x8b] = 8, p[0x8c] = 2, p[0x8d] = 1; memcpy(p + 0x90, &n[0], 4); memcpy(p + 0x94, &n[1], 4); memcpy(p + 0x98, &n[2], 4); memcpy(p + 0x9c, &n[3], 4); }
    hv_pcie_attach(bus, &v->pci); pthread_create(&g->t, NULL, orders, g); return g; }

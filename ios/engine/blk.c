// blk.c: a disk of the machine: a file with a name the guest can ask for. Requests are done by threads of their own, which also hand them back (dm_blk_poll, with the devices' lock): the first processor may be asleep, or busy with something else.
#ifdef __linux__
#define _GNU_SOURCE
#endif
#include "devices.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <unistd.h>
enum { RING = 256, WORKERS = 3, SEGS = HV_VIRTQ_MAX_SEGS - 2, IN = 0, OUT = 1, FLUSH = 4, GET_ID = 8, DISCARD = 11, ZEROES = 13 };
typedef struct { HvVirtqElem e; uint32_t written; int done, given, is_flush; } Req;
struct DmBlk { HvVirtio v; int fd, ro; uint64_t size; char name[21]; Req *ring; uint32_t in, taken, out; int busy, fence; pthread_mutex_t mu; pthread_cond_t cv, idle; };

static int whole(int fd, int in, struct iovec *v, int n, off_t at) { while (n) { ssize_t k = in ? preadv(fd, v, n > 64 ? 64 : n, at) : pwritev(fd, v, n > 64 ? 64 : n, at); if (k < 0 && errno == EINTR) continue; if (k <= 0) return -1; at += k; while (n && (size_t)k >= v->iov_len) k -= (ssize_t)v->iov_len, v++, n--; if (n && k) v->iov_base = (char *)v->iov_base + k, v->iov_len -= (size_t)k; } return 0; }
static int hole(DmBlk *b, uint64_t at, uint64_t len) {
#ifdef __APPLE__
    uint64_t end = (at + len) & ~4095ull; at = (at + 4095) & ~4095ull; if (end <= at) return 0; struct fpunchhole h = {.fp_offset = (off_t)at, .fp_length = (off_t)(end - at)}; return fcntl(b->fd, F_PUNCHHOLE, &h);
#else
    return fallocate(b->fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, (off_t)at, (off_t)len);
#endif
}
static void serve(DmBlk *b, Req *r) {
    HvVirtio *v = &b->v; struct { uint32_t type, rest; uint64_t sector; } h; uint32_t w = hv_virtq_writable(&r->e), left; uint8_t ok = 0; r->written = 0; if (!w || hv_virtq_read(v, &r->e, 0, &h, 16) != 16) return;
    switch (h.type) {
    case IN: case OUT: { int in = h.type == IN; struct iovec io[HV_VIRTQ_MAX_SEGS]; int n = 0; uint64_t sum = 0; uint32_t skip = in ? 0 : 16; left = w - 1; ok = !in && b->ro;
        for (int i = 0; i < r->e.nseg && !ok; i++) { HvVirtqSeg s = r->e.seg[i]; if (s.write != in) continue; if (skip >= s.len) { skip -= s.len; continue; } s.addr += skip, s.len -= skip, skip = 0; if (in) { if (s.len > left) s.len = left; left -= s.len; } if (!s.len) continue; void *p = hv_phys_ptr(v->m, s.addr, s.len); if (!p) ok = 1; else io[n++] = (struct iovec){p, s.len}, sum += s.len; }
        if (!ok && (h.sector > b->size / 512 || sum > b->size - h.sector * 512 || whole(b->fd, in, io, n, (off_t)(h.sector * 512)))) ok = 1;
        if (in && !ok) { r->written = (uint32_t)sum; for (int i = 0; i < r->e.nseg; i++) if (r->e.seg[i].write) hv_dma_written(v->m, r->e.seg[i].addr, r->e.seg[i].len); } break; }
    case FLUSH: break; // worker() drains all prior in-flight requests before running this; host page cache is safe unless the phone itself fails (dm_blk_sync at the end)
    case GET_ID: { char id[20] = ""; memcpy(id, b->name, strlen(b->name)); r->written = hv_virtq_write(v, &r->e, 0, id, w - 1 < 20 ? w - 1 : 20); break; }
    case DISCARD: { if (b->ro) { ok = 1; break; } struct { uint64_t at; uint32_t n, flags; } d; for (uint32_t o = 16; hv_virtq_read(v, &r->e, o, &d, 16) == 16; o += 16) if (d.at < b->size / 512 && d.n) { uint64_t at = d.at * 512, len = (uint64_t)d.n * 512; if (len > b->size - at) len = b->size - at; hole(b, at, len); } break; }
    default: ok = 2; }
    if (ok) { static int said; if (said++ < 20) fprintf(stderr, "disk %s: request %u at %llu failed\n", b->name, h.type, (unsigned long long)h.sector); } hv_virtq_write(v, &r->e, w - 1, &ok, 1); r->written++;
}
static void *worker(void *me) { DmBlk *b = me; for (;;) { pthread_mutex_lock(&b->mu); while (b->taken == b->in || b->fence) pthread_cond_wait(&b->cv, &b->mu); Req *r = &b->ring[b->taken++ % RING]; int fl = r->is_flush; if (fl) { b->fence = 1; while (b->busy) pthread_cond_wait(&b->idle, &b->mu); } else b->busy++; pthread_mutex_unlock(&b->mu); serve(b, r); pthread_mutex_lock(&b->mu); if (fl) { b->fence = 0; pthread_cond_broadcast(&b->cv); } else if (!--b->busy && b->fence) pthread_cond_signal(&b->idle); pthread_mutex_unlock(&b->mu); __atomic_store_n(&r->done, 1, __ATOMIC_RELEASE); hv_dev_lock(b->v.m); dm_blk_poll(b); hv_dev_unlock(b->v.m); } return NULL; }
static void notify(HvVirtio *v, int q) { DmBlk *b = v->dev; int any = 0; while (b->in - b->out < RING) { Req *r = &b->ring[b->in % RING]; int k = hv_virtq_pop(v, q, &r->e); if (!k) break; if (k < 0) { fprintf(stderr, "disk %s: broken request\n", b->name); hv_virtq_push(v, q, &r->e, 0); hv_virtio_interrupt(v); continue; } uint32_t type = 0; r->is_flush = hv_virtq_read(v, &r->e, 0, &type, 4) == 4 && type == FLUSH; r->done = r->given = 0; pthread_mutex_lock(&b->mu); b->in++; pthread_mutex_unlock(&b->mu); any = 1; } if (any) pthread_cond_broadcast(&b->cv); }
void dm_blk_poll(DmBlk *b) { int any = 0; for (uint32_t i = b->out; i != b->in; i++) { Req *r = &b->ring[i % RING]; if (r->given || !__atomic_load_n(&r->done, __ATOMIC_ACQUIRE)) continue; hv_virtq_push(&b->v, 0, &r->e, r->written); r->given = any = 1; } while (b->out != b->in && b->ring[b->out % RING].given) b->out++; if (any) { hv_virtio_interrupt(&b->v); notify(&b->v, 0); } }
void dm_blk_sync(DmBlk *b) { if (!b->ro) fsync(b->fd); }
DmBlk *dm_blk(HvMachine *m, HvPcie *bus, const DmDisk *d) {
    int fd = open(d->path, d->readonly ? O_RDONLY : O_RDWR); struct stat st; if (fd < 0 || fstat(fd, &st)) { if (fd >= 0) close(fd); return NULL; } DmBlk *b = calloc(1, sizeof *b); b->fd = fd; b->ro = d->readonly; b->size = (uint64_t)st.st_size; snprintf(b->name, sizeof b->name, "%s", d->name); b->ring = calloc(RING, sizeof(Req));
    HvVirtio *v = &b->v; hv_virtio_init(v, m, 2, 0x010000, 1, 1ull << 2 | 1ull << 6 | 1ull << 9 | (b->ro ? 1ull << 5 : 1ull << 13)); v->dev = b; v->notify = notify; uint64_t n = b->size / 512; uint32_t segs = SEGS, bs = 512; memcpy(v->config, &n, 8); memcpy(v->config + 12, &segs, 4); memcpy(v->config + 20, &bs, 4);
    uint32_t dis[3] = {0x3fffff, 1, 8}; memcpy(v->config + 36, dis, 12); v->config_len = 60; pthread_mutex_init(&b->mu, NULL); pthread_cond_init(&b->cv, NULL); pthread_cond_init(&b->idle, NULL); for (int i = 0; i < WORKERS; i++) { pthread_t t; pthread_create(&t, NULL, worker, b); pthread_detach(t); } hv_pcie_attach(bus, &v->pci); return b;
}
// ---- random numbers ----
static void random_bytes(HvVirtio *v, int q) { static HvVirtqElem e; static int f = -1; if (f < 0) f = open("/dev/urandom", O_RDONLY); int any = 0; while (hv_virtq_pop(v, q, &e) > 0) { uint8_t b[256]; uint32_t n = hv_virtq_writable(&e); ssize_t k = read(f, b, n < sizeof b ? n : sizeof b); hv_virtq_push(v, q, &e, k > 0 ? hv_virtq_write(v, &e, 0, b, (uint32_t)k) : 0); any = 1; } if (any) hv_virtio_interrupt(v); }
void dm_rng(HvMachine *m, HvPcie *bus) { HvVirtio *v = calloc(1, sizeof *v); hv_virtio_init(v, m, 4, 0x00ff00, 1, 0); v->notify = random_bytes; hv_pcie_attach(bus, &v->pci); }

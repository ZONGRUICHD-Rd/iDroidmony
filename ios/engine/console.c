// console.c: serial ports with names (virtio-console), each a socket the app connects to. As with QEMU, what the guest writes while nobody is there is lost.
#include "devices.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
enum { PORTS = 4, CTL_IN = 2, CTL_OUT = 3, READY = 0, ADD = 1, PORT_READY = 3, OPEN = 6, NAME = 7, ROOM = 1 << 16, MOST = 8 << 20 }; // port 0 is there, but not used
typedef struct { uint32_t id; uint16_t event, value; char name[64]; } Word; // 8 bytes, and a name
typedef struct { DmConsole *c; int n, listen, fd, open, told, up, full; /* full: the guest waits until the app has taken some */ const char *name; uint8_t in[ROOM]; size_t in_n; uint8_t *out; size_t out_n, out_room; pthread_mutex_t mu; int bell[2]; } Port;
struct DmConsole { HvVirtio v; Port p[PORTS]; Word words[32]; int nwords; };
static int rxq(int p) { return p ? 2 + 2 * p : 0; }
static int txq(int p) { return p ? 3 + 2 * p : 1; }
static Word *word(DmConsole *c, int p, int ev, int val) { if (c->nwords >= 32) return NULL; Word *w = &c->words[c->nwords++]; *w = (Word){(uint32_t)p, (uint16_t)ev, (uint16_t)val, ""}; return w; }
static void poke(Port *p) { char x = 0; (void)!write(p->bell[1], &x, 1); }

static int drain_tx(DmConsole *c, int n) { HvVirtio *v = &c->v; Port *p = &c->p[n]; int q = txq(n), any = 0; HvVirtqElem e;
    for (;;) {
        if (n && __atomic_load_n(&p->open, __ATOMIC_ACQUIRE)) { pthread_mutex_lock(&p->mu); int full = p->full = p->out_n >= MOST; pthread_mutex_unlock(&p->mu); if (full) break; }
        if (hv_virtq_pop(v, q, &e) <= 0) break;
        uint32_t len = 0; for (int i = 0; i < e.nseg; i++) if (!e.seg[i].write) len += e.seg[i].len;
        if (n && len && __atomic_load_n(&p->open, __ATOMIC_ACQUIRE)) { pthread_mutex_lock(&p->mu); if (p->out_n + len > p->out_room) { size_t want = (p->out_n + len) * 2; uint8_t *nb = realloc(p->out, want); if (nb) p->out = nb, p->out_room = want; } if (p->out_n + len <= p->out_room) { hv_virtq_read(v, &e, 0, p->out + p->out_n, len); p->out_n += len; } pthread_mutex_unlock(&p->mu); poke(p); }
        hv_virtq_push(v, q, &e, 0); any = 1; }
    return any; }

static void notify(HvVirtio *v, int q) { DmConsole *c = v->dev; HvVirtqElem e; int any = 0;
    if (q == CTL_OUT) while (hv_virtq_pop(v, q, &e) > 0) { Word w = {0}; hv_virtq_read(v, &e, 0, &w, 8); if (w.event == READY && w.value) for (int i = 1; i < PORTS; i++) word(c, i, ADD, 1); else if (w.event == PORT_READY && w.id && w.id < PORTS) { Port *p = &c->p[w.id]; Word *nw = word(c, (int)w.id, NAME, 1); if (nw) snprintf(nw->name, sizeof nw->name, "%s", p->name); p->up = 1; p->told = 0; } hv_virtq_push(v, q, &e, 0); any = 1; }
    else if (q & 1) { int n = q == 1 ? 0 : (q - 3) / 2; if (n < PORTS) any |= drain_tx(c, n); }
    if (any) hv_virtio_interrupt(v); if (c->nwords) dm_console_poll(c); }
void dm_console_poll(DmConsole *c) { HvVirtio *v = &c->v; HvVirtqElem e; int any = 0; if (!(v->status & 4)) return;
    for (int i = 1; i < PORTS; i++) { Port *p = &c->p[i]; int o = __atomic_load_n(&p->open, __ATOMIC_ACQUIRE); if (p->up && o != p->told) { p->told = o; word(c, i, OPEN, o); } if (!p->up) continue; if (__atomic_load_n(&p->full, __ATOMIC_RELAXED)) any |= drain_tx(c, i); if (!__atomic_load_n(&p->in_n, __ATOMIC_ACQUIRE)) continue; pthread_mutex_lock(&p->mu); size_t k = 0; const int was = p->in_n == ROOM; while (k < p->in_n && hv_virtq_pop(v, rxq(i), &e) > 0) { uint32_t w = hv_virtq_writable(&e), n = p->in_n - k < w ? (uint32_t)(p->in_n - k) : w; hv_virtq_write(v, &e, 0, p->in + k, n); hv_virtq_push(v, rxq(i), &e, n); k += n; any = 1; } if (k) { memmove(p->in, p->in + k, p->in_n - k); __atomic_store_n(&p->in_n, p->in_n - k, __ATOMIC_RELEASE); } pthread_mutex_unlock(&p->mu); if (k && was) poke(p); /* it does not listen while there is no room */ }
    int k = 0; while (k < c->nwords && hv_virtq_pop(v, CTL_IN, &e) > 0) { Word *w = &c->words[k++]; uint32_t n = 8 + (uint32_t)strlen(w->name); hv_virtq_write(v, &e, 0, w, n); hv_virtq_push(v, CTL_IN, &e, n); any = 1; } if (k) memmove(c->words, c->words + k, (size_t)(c->nwords -= k) * sizeof(Word)); if (any) hv_virtio_interrupt(v); }

static void *port(void *me) { Port *p = me; HvMachine *m = p->c->v.m; uint8_t *b = malloc(ROOM); for (;;) { p->fd = accept(p->listen, NULL, NULL); if (p->fd < 0) { usleep(100000); continue; } fcntl(p->fd, F_SETFL, O_NONBLOCK);
        pthread_mutex_lock(&p->mu); free(p->out); p->out = NULL; p->out_n = p->out_room = 0; __atomic_store_n(&p->in_n, 0, __ATOMIC_RELEASE); pthread_mutex_unlock(&p->mu); __atomic_store_n(&p->open, 1, __ATOMIC_RELEASE); hv_machine_wake(m); uint8_t *o = NULL; size_t n = 0, done = 0;
        for (;;) { if (done == n) { free(o); o = NULL; done = 0; pthread_mutex_lock(&p->mu); o = p->out, n = p->out_n; p->out = NULL, p->out_n = p->out_room = 0; const int full = p->full; pthread_mutex_unlock(&p->mu); if (full) hv_machine_wake(m); }
            size_t space = ROOM - __atomic_load_n(&p->in_n, __ATOMIC_ACQUIRE); struct pollfd f[2] = {{(space || n > done) ? p->fd : -1, (short)((space ? POLLIN : 0) | (n > done ? POLLOUT : 0)), 0}, {p->bell[0], POLLIN, 0}}; if (poll(f, 2, -1) < 0) continue; if (f[1].revents) { uint8_t x[64]; while (read(p->bell[0], x, sizeof x) > 0) {} }
            if (f[0].revents & (POLLERR | POLLNVAL)) break;
            if (f[0].revents & POLLOUT) { ssize_t k = write(p->fd, o + done, n - done); if (k > 0) done += (size_t)k; else if (k < 0 && (errno == EAGAIN || errno == EINTR)) ; else break; } else if (!space && (f[0].revents & POLLHUP)) break;
            if (space && (f[0].revents & (POLLIN | POLLHUP))) { ssize_t k = read(p->fd, b, space); if (k <= 0) { if (k < 0 && (errno == EAGAIN || errno == EINTR)) continue; break; } pthread_mutex_lock(&p->mu); memcpy(p->in + p->in_n, b, (size_t)k); __atomic_store_n(&p->in_n, p->in_n + (size_t)k, __ATOMIC_RELEASE); pthread_mutex_unlock(&p->mu); hv_machine_wake(m); } }
        free(o); __atomic_store_n(&p->open, 0, __ATOMIC_RELEASE); close(p->fd); hv_machine_wake(m); } return NULL; }
DmConsole *dm_console(HvMachine *m, HvPcie *bus, const char *const names[3], const char *const paths[3]) {
    DmConsole *c = calloc(1, sizeof *c); HvVirtio *v = &c->v; hv_virtio_init(v, m, 3, 0x078000, 2 + 2 * PORTS, 1ull << 1); v->dev = c; v->notify = notify; uint32_t n = PORTS; memcpy(v->config + 4, &n, 4); v->config_len = 12;
    for (int i = 1; i < PORTS; i++) { Port *p = &c->p[i]; p->c = c; p->n = i; p->name = names[i - 1]; pthread_mutex_init(&p->mu, NULL); if (!paths[i - 1]) continue; struct sockaddr_un a = {.sun_family = AF_UNIX}; snprintf(a.sun_path, sizeof a.sun_path, "%s", paths[i - 1]); unlink(a.sun_path); p->listen = socket(AF_UNIX, SOCK_STREAM, 0); if (pipe(p->bell) || bind(p->listen, (struct sockaddr *)&a, sizeof a) || listen(p->listen, 1)) { fprintf(stderr, "port %s: %s\n", p->name, strerror(errno)); return NULL; } fcntl(p->bell[0], F_SETFL, O_NONBLOCK); fcntl(p->bell[1], F_SETFL, O_NONBLOCK); pthread_t t; pthread_create(&t, NULL, port, p); pthread_detach(t); }
    hv_pcie_attach(bus, &v->pci); return c;
}

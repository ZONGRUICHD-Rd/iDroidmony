// net.c: the guest's way to the internet: libslirp (https://gitlab.freedesktop.org/slirp/libslirp, BSD-3-Clause), a small network in the program, as QEMU has it: 10.0.2.2 is the host, 10.0.2.3 answers for names, the guest is 10.0.2.15.
// The library is looked for when the machine is made: in the app it comes with UTM's QEMU. It wants to be called by one thread only: that thread is here, and the frames wait in two queues.
#include "net.h"
#include <arpa/inet.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

// what of libslirp.h is used here, as in version 4 of its settings
typedef struct Slirp Slirp;
typedef struct { ssize_t (*send_packet)(const void *, size_t, void *); void (*guest_error)(const char *, void *); int64_t (*clock_get_ns)(void *); void *(*timer_new)(void (*)(void *), void *, void *); void (*timer_free)(void *, void *); void (*timer_mod)(void *, int64_t, void *); void (*register_poll_fd)(int, void *), (*unregister_poll_fd)(int, void *); void (*notify)(void *); void (*init_completed)(Slirp *, void *); void *(*timer_new_opaque)(int, void *, void *); void *later[2]; } Calls;
typedef struct { uint32_t version; int restricted; bool in_enabled; struct in_addr network, mask, host; bool in6_enabled; struct in6_addr prefix6; uint8_t prefix6_len; struct in6_addr host6; const char *hostname, *tftp_name, *tftp_path, *bootfile; struct in_addr dhcp_start, nameserver; struct in6_addr nameserver6; const char **dnssearch; const char *domainname; size_t mtu, mru; bool no_loopback, emu; struct sockaddr_in *out; struct sockaddr_in6 *out6; bool no_dns, no_dhcp; uint8_t later[32]; } Wishes;
enum { IN = 1, OUT = 2, PRI = 4, ERR = 8, HUP = 16 };
static Slirp *(*s_new)(const Wishes *, const Calls *, void *); static void (*s_fill)(Slirp *, uint32_t *, int (*)(int, int, void *), void *), (*s_poll)(Slirp *, int, int (*)(int, void *), void *), (*s_input)(Slirp *, const uint8_t *, int), (*s_timer)(Slirp *, int, void *);

enum { ROOM = 1024 }; typedef struct { uint32_t n; uint8_t *b; } Frame; typedef struct { Frame f[ROOM]; _Atomic uint32_t in, out; } Queue; // one thread puts, one takes
static Queue guest, host; static Slirp *slirp; static HvMachine *machine; static HvVirtioNet *net; static int wake[2]; static _Atomic int waked;
static struct pollfd fds[1024]; static int nfds; static struct { int used, id; void *me; int64_t at; } timers[16];
static int put(Queue *q, const void *b, uint32_t n) { uint32_t i = q->in; if (i - atomic_load(&q->out) == ROOM) return 0; uint8_t *p = malloc(n ? n : 1); if (!p) return 0; if (n) memcpy(p, b, n); Frame *f = &q->f[i % ROOM]; f->b = p; f->n = n; atomic_store(&q->in, i + 1); return 1; }
static Frame *first(Queue *q) { uint32_t o = q->out; return o == atomic_load(&q->in) ? NULL : &q->f[o % ROOM]; }
static void done(Queue *q) { free(q->f[q->out % ROOM].b); atomic_fetch_add(&q->out, 1); }
static int64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (int64_t)t.tv_sec * 1000000000 + t.tv_nsec; }
static void poke(void) { if (!atomic_exchange(&waked, 1)) { char c = 0; (void)!write(wake[1], &c, 1); } }

static ssize_t out(const void *b, size_t n, void *me) { (void)me; if (n < 65536 && put(&guest, b, (uint32_t)n)) hv_machine_wake(machine); return (ssize_t)n; } // no room: lost, as on any network
static void wrong(const char *s, void *me) { (void)me; fprintf(stderr, "network: %s\n", s); }
static int64_t clock_(void *me) { (void)me; return now(); }
static void *timer(int id, void *what, void *me) { (void)me; for (int i = 0; i < 16; i++) if (!timers[i].used) { timers[i].used = 1; timers[i].id = id; timers[i].me = what; timers[i].at = -1; return &timers[i]; } return NULL; }
static void no_timer(void *t, void *me) { (void)me; if (t) *(int *)t = 0; }
static void set_timer(void *t, int64_t ms, void *me) { (void)me; for (int i = 0; i < 16; i++) if (t == &timers[i]) timers[i].at = ms; }
static void none(int f, void *me) { (void)f, (void)me; }
static void notify(void *me) { (void)me; poke(); }
static const Calls calls = {.send_packet = out, .guest_error = wrong, .clock_get_ns = clock_, .timer_free = no_timer, .timer_mod = set_timer, .register_poll_fd = none, .unregister_poll_fd = none, .notify = notify, .timer_new_opaque = timer};
static int add(int f, int e, void *me) { (void)me; if (nfds == 1024) return -1; fds[nfds] = (struct pollfd){f, (short)((e & IN ? POLLIN : 0) | (e & OUT ? POLLOUT : 0) | (e & PRI ? POLLPRI : 0)), 0}; return nfds++; }
static int got(int i, void *me) { (void)me; if (i < 0) return 0; int r = fds[i].revents; return (r & POLLIN ? IN : 0) | (r & POLLOUT ? OUT : 0) | (r & POLLPRI ? PRI : 0) | (r & POLLERR ? ERR : 0) | (r & POLLHUP ? HUP : 0); }

static void *work(void *me) {
    for (;;) {
        uint32_t ms = 1000; int64_t t = now() / 1000000; for (int i = 0; i < 16; i++) if (timers[i].used && timers[i].at >= 0) { int64_t left = timers[i].at > t ? timers[i].at - t : 0; if (left < ms) ms = (uint32_t)left; }
        nfds = 1; fds[0] = (struct pollfd){wake[0], POLLIN, 0}; s_fill(slirp, &ms, add, NULL); int r = poll(fds, (nfds_t)nfds, (int)ms);
        if (r > 0 && fds[0].revents) { char b[64]; while (read(wake[0], b, sizeof b) > 0) {} atomic_store_explicit(&waked, 0, memory_order_seq_cst); }
        s_poll(slirp, r < 0, got, NULL); t = now() / 1000000; for (int i = 0; i < 16; i++) if (timers[i].used && timers[i].at >= 0 && timers[i].at <= t) { timers[i].at = -1; s_timer(slirp, timers[i].id, timers[i].me); }
        for (Frame *f; (f = first(&host)); done(&host)) s_input(slirp, f->b, (int)f->n);
    }
    return me;
}
static void sent(void *me, const uint8_t *b, uint32_t n) { (void)me; if (put(&host, b, n)) poke(); }
void dm_net_poll(void) { if (net) for (Frame *f; (f = first(&guest)) && hv_virtio_net_receive(net, f->b, f->n); done(&guest)) {} }
void dm_net_attach(HvMachine *m, HvVirtioNet *n) {
    void *l = NULL; for (const char *const *p = (const char *const[]){"@rpath/slirp.0.framework/slirp.0", "libslirp.so.0", "/opt/homebrew/lib/libslirp.0.dylib", NULL}; *p && !l; p++) l = dlopen(*p, RTLD_NOW | RTLD_LOCAL); if (!l) { fprintf(stderr, "no network: %s\n", dlerror()); return; }
    *(void **)&s_new = dlsym(l, "slirp_new"); *(void **)&s_fill = dlsym(l, "slirp_pollfds_fill"); *(void **)&s_poll = dlsym(l, "slirp_pollfds_poll"); *(void **)&s_input = dlsym(l, "slirp_input"); *(void **)&s_timer = dlsym(l, "slirp_handle_timer"); if (!s_new || !s_fill || !s_poll || !s_input || !s_timer || pipe(wake)) { fprintf(stderr, "no network: another libslirp\n"); return; }
    for (int i = 0; i < 2; i++) fcntl(wake[i], F_SETFL, O_NONBLOCK), fcntl(wake[i], F_SETFD, FD_CLOEXEC);
    static Wishes w = {.version = 4, .in_enabled = true, .hostname = "droidmony", .mtu = 1500, .mru = 1500}; inet_pton(AF_INET, "10.0.2.0", &w.network); inet_pton(AF_INET, "255.255.255.0", &w.mask); inet_pton(AF_INET, "10.0.2.2", &w.host); inet_pton(AF_INET, "10.0.2.15", &w.dhcp_start); inet_pton(AF_INET, "10.0.2.3", &w.nameserver);
    machine = m; if (!(slirp = s_new(&w, &calls, NULL))) { fprintf(stderr, "no network: libslirp does not start\n"); return; } net = n; n->transmit = sent; pthread_t t; pthread_create(&t, NULL, work, NULL); pthread_detach(t);
}

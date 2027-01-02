// board.c: the virtual machine: the engine of Henge and WindowsiOS (ios/engine/engine.sh), which runs the guest's ARM code nearly as it is, with just the devices our Linux needs and no firmware: Linux is started directly.
#include <mach/mach_time.h>
#include "venus.h"
#include "board.h"
#include "devices.h"
#include "dispatch.h"
#include "gicv3.h"
#include "mmu.h"
#include "pl011.h"
#include "pl031.h"
#include "timer.h"
#include "virtio_net.h"
#include "net.h"
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#ifdef __APPLE__
#include <sys/sysctl.h>
#endif
#include <unistd.h>
#ifdef __APPLE__
#include <sys/ucontext.h>
#include <pthread/qos.h>
#define PC(u) ((u)->uc_mcontext->__ss.__pc)
#define REG(u, n) ((n) == 29 ? (u)->uc_mcontext->__ss.__fp : (u)->uc_mcontext->__ss.__lr)
#else
#include <ucontext.h>
#define PC(u) ((u)->uc_mcontext.pc)
#define REG(u, n) ((u)->uc_mcontext.regs[n])
#endif
static HvMachine m; static HvCpu cpus[HV_MAX_CPUS]; static int ncpus; static HvGic *gic; static HvPl031 *rtc; static DmBlk *blk[12]; static int nblk; static DmConsole *con; static DmGpu *gpu; static FILE *serial; static volatile int over;

static pthread_mutex_t hold_mu = PTHREAD_MUTEX_INITIALIZER; static pthread_cond_t hold_cv = PTHREAD_COND_INITIALIZER;
static volatile int held, heat; void dm_hold(int on) { pthread_mutex_lock(&hold_mu); held = on; if (!on) pthread_cond_broadcast(&hold_cv); pthread_mutex_unlock(&hold_mu); if (on) hv_machine_kick_all(&m); } void dm_heat(int level) { heat = level; }
static void urgency(int cpu);
static uint64_t tick(HvMachine *mm, HvCpu *c) {
    if (__atomic_load_n(&held, __ATOMIC_ACQUIRE) && !over) { HvPerCpu *p = c->pc_state; hv_big_unlock(mm); __atomic_store_n(&p->tlb_live, 0, __ATOMIC_SEQ_CST); __atomic_store_n(&p->active, 0, __ATOMIC_SEQ_CST); hv_cpu_ack_wake(c);
        pthread_mutex_lock(&hold_mu); while (held && !over) pthread_cond_wait(&hold_cv, &hold_mu); pthread_mutex_unlock(&hold_mu);
        for (;;) { __atomic_store_n(&p->active, 1, __ATOMIC_SEQ_CST); if (!__atomic_load_n(&mm->stw_active, __ATOMIC_SEQ_CST)) break; __atomic_store_n(&p->active, 0, __ATOMIC_SEQ_CST); pthread_mutex_lock(&mm->stw_mu); while (mm->stw_active) pthread_cond_wait(&mm->stw_cv, &mm->stw_mu); pthread_mutex_unlock(&mm->stw_mu); }
        if (__atomic_load_n(&mm->kicker_sleeps, __ATOMIC_SEQ_CST)) hv_kicker_wake(mm); __atomic_store_n(&p->tlb_live, 1, __ATOMIC_SEQ_CST); hv_cpu_process_requests(c); hv_big_lock(mm); }
    static __thread int known; if (known != heat) known = heat, urgency((int)c->index); if (c->index) return hv_timer_update(gic, c); hv_dev_lock(mm); uint64_t t = hv_timer_update(gic, c); hv_pl031_tick(rtc); for (int i = 0; i < nblk; i++) dm_blk_poll(blk[i]); if (con) dm_console_poll(con); dm_net_poll(); hv_dev_unlock(mm); return t; }
static void put(void *me, uint8_t c) { (void)me; if (serial) { fputc(c, serial); if (c == '\n') fflush(serial); } }
static const char *load(const char *path, uint64_t at, uint64_t end, uint64_t *size) { FILE *f = path ? fopen(path, "rb") : NULL; if (!f) return "a file of the machine is missing"; struct stat s; fstat(fileno(f), &s); *size = (uint64_t)s.st_size; const char *e = NULL; if (at + *size > end || fread(m.main_ram->host + (at - DM_RAM), 1, *size, f) != *size) e = "a file of the machine cannot be read"; fclose(f); return e; }

/// The phone's processors are not alike (iPhone 18 Pro: 2 fast ones, 4 slow ones), and iOS lets nobody choose one. But what is more urgent gets the fast ones first: so the first of the machine's processors are more urgent than the others, as many as there
/// are fast ones, and the machine's kernel is told (tree.c) and puts the app in front there. Before, an app's main thread was on a slow one half of the time.
static int big;
static void sizes(void) {
#ifdef __APPLE__
    int n = 0, k = 0; size_t s = sizeof n; if (sysctlbyname("hw.nperflevels", &n, &s, NULL, 0) || n < 2) return; s = sizeof k; if (sysctlbyname("hw.perflevel0.logicalcpu", &k, &s, NULL, 0)) return; big = k;
#else
    if (getenv("BIG")) big = atoi(getenv("BIG"));
#endif
    if (big >= ncpus || big < 0) big = 0; fprintf(stderr, "processors: %d, fast: %d\n", ncpus, big);
}
static struct sigaction before[32];
static void place(uint64_t pc) { Dl_info d; pc &= 0xffffffffffffull; if (dladdr((void *)(uintptr_t)pc, &d) && d.dli_fname) fprintf(stderr, "  in %s +%llx %s\n", d.dli_fname, (unsigned long long)(pc - (uint64_t)(uintptr_t)d.dli_fbase), d.dli_sname ? d.dli_sname : ""); else fprintf(stderr, "  in %llx\n", (unsigned long long)pc); }
static void fell(int n, siginfo_t *i, void *u) { uint64_t pc = PC((ucontext_t *)u), at = (uint64_t)(uintptr_t)m.jit.base; fprintf(stderr, "signal %d at %llx (%s%llx), address %p\n", n, (unsigned long long)pc, pc - at < m.jit.capacity * 4 ? "in the machine's code +" : "the program's, the machine's code is at ", (unsigned long long)(pc - at < m.jit.capacity * 4 ? pc - at : at), i->si_addr); if (n == SIGILL && pc - at < m.jit.capacity * 4) fprintf(stderr, "  the instruction %08x\n", *(const uint32_t *)(uintptr_t)pc); for (int k = 0; k < ncpus; k++) fprintf(stderr, "  processor %d: %llx, level %u\n", k, (unsigned long long)cpus[k].pc, cpus[k].el); fflush(stderr); if (serial) fflush(serial); sigaction(n, &before[n], NULL);
    if (pc - at >= m.jit.capacity * 4) { place(pc); place(REG((ucontext_t *)u, 30)); uint64_t *f = (uint64_t *)(uintptr_t)REG((ucontext_t *)u, 29); for (int k = 0; k < 14 && f && !((uintptr_t)f & 7); k++) { place(f[1]); fflush(stderr); uint64_t *next = (uint64_t *)(uintptr_t)f[0]; if (next <= f) break; f = next; } dm_venus_tale(); fflush(stderr); } } // and it happens again

const char *dm_create(const DmConfig *c) {
    int r = c->jit_rx ? hv_machine_init_jit(&m, c->jit_rx, c->jit_rw, c->jit) : hv_machine_init(&m, c->jit ? c->jit : (size_t)384 << 20); if (r) return "no executable memory: is JIT on?"; signal(SIGPIPE, SIG_IGN); struct sigaction f = {.sa_flags = SA_SIGINFO | SA_ONSTACK, .sa_sigaction = fell}; sigaction(SIGSEGV, &f, &before[SIGSEGV]); sigaction(SIGBUS, &f, &before[SIGBUS]); sigaction(SIGILL, &f, &before[SIGILL]); m.stats_interval = c->stats; ncpus = c->cpus < 1 ? 1 : c->cpus > HV_MAX_CPUS ? HV_MAX_CPUS : c->cpus; sizes(); if (c->serial) serial = fopen(c->serial, "a");
    uint64_t size = (uint64_t)c->memory << 20, end = DM_RAM + size, n; void *ram = c->ram ? c->ram : mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (ram == MAP_FAILED) return "not enough memory"; hv_machine_add_ram(&m, DM_RAM, size, ram, 0);
    uint64_t image = DM_RAM + (2u << 20), rd = 0, rdn = 0; const char *e = load(c->kernel, image, end, &n); if (e) return e; if (c->initrd) { struct stat s; if (stat(c->initrd, &s)) return "the first files of the machine are missing"; rd = (end - (16u << 20) - (uint64_t)s.st_size) & ~0xffffull; if ((e = load(c->initrd, rd, end, &rdn))) return e; }
    dm_mem_apart(c->apart); uint32_t rows[5]; int venus = 0; for (const char *d = c->vulkan; d && *d && !venus;) { char p[1024]; size_t k = strcspn(d, "\n"); snprintf(p, sizeof p, "%.*s", (int)k, d); d += k; if (*d) d++; venus = dm_venus_driver(p, rows); } char words[2048], drawn[96] = ""; if (venus) snprintf(drawn, sizeof drawn, " drmy.rows=%u,%u,%u,%u,%u", rows[0], rows[1], rows[2], rows[3], rows[4]); /* for ios/guest/prepare.cc */ if (c->layers) strcat(drawn, " drmy.layers=1"); /* for screen.cc */ snprintf(words, sizeof words, "%s%s tlb_keeps norandmaps", c->words, drawn); // our kernel would leave out what this TLB needs (ios/guest/kernel.patch); and a library that lies at the same place in every program is translated once, not once for each
    size_t tn; uint8_t *t = dm_tree(ncpus, big, DM_RAM, size, rd, rdn, words, &tn); uint64_t tree = end - (4u << 20); memcpy(m.main_ram->host + (tree - DM_RAM), t, tn); free(t);
    gic = hv_gicv3_create(&m, DM_GICD, DM_GICR); HvGicIts *its = hv_gicv3_its_create(&m, gic, DM_ITS); (void)its; HvPl011 *u = hv_pl011_create(&m, gic, DM_UART, DM_IRQ_UART); u->output = put; rtc = hv_pl031_create(&m, gic, DM_RTC, DM_IRQ_RTC);
    HvPcie *bus = hv_pcie_create(&m, gic, DM_ECAM, 0x100000, DM_MMIO, DM_MMIO_SIZE, DM_IRQ_PCI); hv_pcie_add_high_mmio(bus, DM_HIGH, DM_HIGH_SIZE);
    for (int i = 0; i < c->disks; i++) if (!(blk[nblk++] = dm_blk(&m, bus, &c->disk[i]))) return "a disk of the machine cannot be opened"; if (!(gpu = dm_gpu(&m, bus, c->width, c->height, c->picture, c->layers, c->me, venus))) return "no display";
    static const char *const names[3] = {"moe.n4tsu.droidmony.ctl", "moe.n4tsu.droidmony.snd", "moe.n4tsu.droidmony.dev"}; if (c->ports[0] && !(con = dm_console(&m, bus, names, c->ports))) return "no connection to the machine"; dm_rng(&m, bus); static const uint8_t mac[6] = {0x52, 0x54, 0, 0x12, 0x34, 0x56}; dm_net_attach(&m, hv_virtio_net_create(&m, bus, mac));
    m.tick = tick; for (int i = 0; i < ncpus; i++) { HvCpu *p = &cpus[i]; hv_cpu_reset_index(p, &m, (uint32_t)i); p->mpidr = 0x80000000ull | (uint32_t)i; p->off = i > 0; if (!i) p->pc = image, p->x[0] = tree; } return NULL;
}
/// The efficient cores need a fraction of the power for the same work; threads for which "utility" is enough run nowhere else.
static void urgency(int cpu) {
    int h = heat; m.lax[cpu] = cpu < big && h < 3 ? 0 : cpu < big || h < 2 ? 1 : 2;
#ifdef __APPLE__
    if (cpu < big && h < 3) pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, -10); /* still behind the threads that draw the screen */ else pthread_set_qos_class_self_np(cpu < big || h < 2 || !big ? QOS_CLASS_USER_INITIATED : QOS_CLASS_UTILITY, 0);
#endif
}
static void ready(int cpu) { static __thread int done; if (done) return; done = 1; 
#ifdef __APPLE__
    char name[16]; snprintf(name, sizeof name, "cpu %d", cpu); pthread_setname_np(name);
#endif
    stack_t s = {.ss_sp = malloc(1 << 16), .ss_size = 1 << 16}; sigaltstack(&s, NULL); sigset_t b; sigfillset(&b); sigdelset(&b, SIGSEGV); sigdelset(&b, SIGBUS); sigdelset(&b, SIGILL); sigdelset(&b, SIGTRAP); sigdelset(&b, SIGFPE); sigdelset(&b, SIGABRT); pthread_sigmask(SIG_BLOCK, &b, NULL);
    urgency(cpu);
}
static void *other(void *p) { ready((int)((HvCpu *)p - cpus)); hv_run(p); return NULL; }
/// A line every 5 s in which much was translated or became invalid, or all of it was thrown away and begun anew: whether pauses come from there.
static void work(void) {
    static HvStats old; static uint64_t at; uint64_t now = mach_absolute_time(); double s = (double)(now - at) / 24e6; /* the counter of all iPhones */ if (at && s < 5) return; HvStats n = m.stats;
    if (at && (n.translations - old.translations > 5000 || n.flush_smc - old.flush_smc > 500 || n.block_flushes != old.block_flushes)) { time_t t = time(NULL); struct tm d; localtime_r(&t, &d); fprintf(stderr, "%02d:%02d:%02d translated %llu blocks in %.1f s, which took the processors %.0f ms (%.0f of them for placing it: %.0f room and links, %.0f writing, %.0f caches), and %.0f ms of waiting for each other; %llu pages of code became invalid; room %zu of %zu MB; begun anew %llu times (full %llu, %llu parts emptied in %.1f ms, the longest %.1f); processors idle %.0f%%, asleep %llu times\n", d.tm_hour, d.tm_min, d.tm_sec, (unsigned long long)(n.translations - old.translations), s, (double)(n.translate_ticks - old.translate_ticks) / 24e3, (double)(n.place_ticks - old.place_ticks) / 24e3, (double)(n.place_part[0] - old.place_part[0]) / 24e3, (double)(n.place_part[1] - old.place_part[1]) / 24e3, (double)(n.place_part[2] - old.place_part[2]) / 24e3, (double)(n.tr_wait_ticks - old.tr_wait_ticks) / 24e3, (unsigned long long)(n.flush_smc - old.flush_smc), m.jit.used >> 18, m.jit.capacity >> 18, (unsigned long long)n.block_flushes, (unsigned long long)n.flush_full, (unsigned long long)(n.parts_emptied - old.parts_emptied), (double)(n.part_ticks - old.part_ticks) / 24e3, (double)n.part_worst / 24e3, 100.0 * (double)(n.wfi_ticks - old.wfi_ticks) / (double)(now - at) / ncpus, (unsigned long long)(n.wfi - old.wfi)); }
    old = n; at = now; }
/// Makes the processors look up from the code they run: all of them every 2 ms, and one whose timer is due within a quarter of a millisecond. This thread sleeps until then: each time it wakes it takes a fast core away from somebody.
/// While none of them has anything to do it sleeps until one does (hv_kicker_wake): 500 times a second for nothing kept the phone from resting at all.
/// What the phone pays: wake-ups, processor time and, where the system tells, energy. Every 30 s of work, for comparing versions.
static void cost(void) {
    static HvStats old; static uint64_t at, was[DM_POWER]; uint64_t now = mach_absolute_time(), p[DM_POWER] = {0}; double s = (double)(now - at) / 24e6; if (at && s < 30) return; HvStats n = m.stats; int known = dm_power(p);
    if (at) { char e[120] = ""; if (known) snprintf(e, sizeof e, "; the app: %.0f %% of one processor, %.0f wake-ups/s, %.0f mW, graphics %.1f %%", (double)(p[0] - was[0]) / 1e7 / s, (double)(p[1] - was[1]) / s, (double)(p[2] - was[2]) / 1e6 / s, (double)(p[3] - was[3]) / 1e7 / s);
#define PER(x) ((double)(n.x - old.x) / s)
        fprintf(stderr, "cost: processors asleep %.0f %%, waiting awake %.1f %%; in a second %.0f sleeps (%.0f woken, %.0f by time), %.0f waits for them, %.0f not needed%s\n", PER(wfi_ticks) / 24e4 / ncpus, PER(wfi_awake) / 24e4 / ncpus, PER(wfi_woken) + PER(wfi_timed), PER(wfi_woken), PER(wfi_timed), PER(wfi_naps), PER(wfi_none), e);
        char w[700]; dm_threads(w, sizeof w, s); if (*w) fprintf(stderr, "cost: threads, %% of a processor: %s; %.0f pieces translated in a second, %.1f %%; %.0f waits for a TLB order, %.1f %%\n", w, PER(translations), PER(translate_ticks) / 24e4, PER(syncs), PER(sync_ticks) / 24e4); }
#undef PER
    old = n; memcpy(was, p, sizeof was); at = now; }
static int active(void) { int n = 0; for (int k = 0; k < ncpus; k++) n |= __atomic_load_n(&m.percpu[k].active, __ATOMIC_SEQ_CST); return n; } 
static void *kicks(void *p) {
#ifdef __APPLE__
    pthread_setname_np("kicks");     pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#endif
    uint64_t all = 0; int still = 0; while (!over) { int busy = active();
        if (busy) still = 0; else if (++still > 1) { pthread_mutex_lock(&m.kicker_mu); __atomic_store_n(&m.kicker_sleeps, 1, __ATOMIC_SEQ_CST); if (!active() && !over) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); t.tv_sec += 5; while (m.kicker_sleeps && !over && !pthread_cond_timedwait(&m.kicker_cv, &m.kicker_mu, &t)) {} } __atomic_store_n(&m.kicker_sleeps, 0, __ATOMIC_SEQ_CST); pthread_mutex_unlock(&m.kicker_mu); still = 0; busy = 1; }
        uint64_t now = mach_absolute_time(), at = now + 48000 /* 2 ms */; if (now >= all) { all = at; hv_machine_kick_all(&m); work(); cost(); } else if (all < at) at = all;
        if (busy) for (int k = 0; k < ncpus; k++) { if (!__atomic_load_n(&m.percpu[k].active, __ATOMIC_SEQ_CST)) continue; /* it sleeps, and for no longer than that */ uint64_t due = __atomic_load_n(&cpus[k].timer_due, __ATOMIC_RELAXED); if (!due) continue; if (now < due) { if (due < at) at = due; } else if (!__atomic_load_n(&cpus[k].exit_req, __ATOMIC_RELAXED)) __atomic_store_n(&cpus[k].exit_req, 1, __ATOMIC_SEQ_CST); }
        uint64_t left = (at - now) / 24; usleep(left < 250 ? 250 : (useconds_t)left); } return p; }
int dm_run(void) {
    pthread_attr_t a; pthread_attr_init(&a); pthread_attr_setstacksize(&a, 8u << 20); pthread_t t[HV_MAX_CPUS], k; for (int i = 1; i < ncpus; i++) pthread_create(&t[i], &a, other, &cpus[i]); pthread_create(&k, NULL, kicks, NULL); ready(0); int r = hv_run(&cpus[0]), how = cpus[0].halted; pthread_mutex_lock(&hold_mu); over = 1; pthread_cond_broadcast(&hold_cv); pthread_mutex_unlock(&hold_mu); hv_kicker_wake(&m);
    if (!how) fprintf(stderr, "the engine stopped: %d at %llx, level %u\n", r, (unsigned long long)cpus[0].pc, cpus[0].el); hv_machine_halt(&m, HV_HALT_SHUTDOWN); for (int i = 1; i < ncpus; i++) pthread_join(t[i], NULL); pthread_join(k, NULL); for (int i = 0; i < nblk; i++) dm_blk_sync(blk[i]); if (serial) fflush(serial); return !how ? 2 : how == 2;
}
void *dm_shared(uint32_t id, size_t *size) { return gpu ? dm_gpu_shared(gpu, id, size) : NULL; }
void *dm_borrow(uint32_t id, size_t *size, int *hold) { return gpu ? dm_gpu_borrow(gpu, id, size, hold) : NULL; }
void dm_give_back(int hold) { dm_mem_done(hold); }
void dm_shown(uint64_t frame, int kept) { if (gpu) dm_gpu_shown(gpu, frame, kept); }
void dm_stop(void) { hv_machine_halt(&m, HV_HALT_HOST); pthread_mutex_lock(&hold_mu); held = 0; pthread_cond_broadcast(&hold_cv); pthread_mutex_unlock(&hold_mu); }

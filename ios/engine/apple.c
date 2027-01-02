// apple.c: what the engine needs of iOS (and macOS, where it is tried): executable memory, and memory for the machine
#include "board.h"
#include <TargetConditionals.h>
#include <errno.h>
#include <setjmp.h>
#include <signal.h>
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <mach/mach_error.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <unistd.h>
extern kern_return_t mach_memory_entry_ownership(mem_entry_name_port_t, task_t, int, int);

// Nothing here may end the app: whatever goes wrong comes back as a sentence.
static sigjmp_buf back; static volatile sig_atomic_t trying; static struct sigaction was[4]; static const int bad[4] = {SIGTRAP, SIGBUS, SIGSEGV, SIGILL};
static void missed(int n, siginfo_t *i, void *u) { (void)i, (void)u; if (trying) siglongjmp(back, n); signal(n, SIG_DFL); raise(n); }
static void careful(int on) { struct sigaction a = {.sa_flags = SA_SIGINFO, .sa_sigaction = missed}; for (int k = 0; k < 4; k++) if (on) sigaction(bad[k], &a, &was[k]); else sigaction(bad[k], &was[k], NULL); trying = on; }
#if TARGET_OS_IPHONE && !TARGET_OS_SIMULATOR
/// iOS 26 and later (Darwin 25). Not __builtin_available: a program built with an older SDK (Xcode 16) is told a smaller number there, and the engine never asked.
static int guarded(void) { char s[32] = {0}; size_t n = sizeof s - 1; return !sysctlbyname("kern.osrelease", s, &n, NULL, 0) && atoi(s) >= 25; }
static uint64_t ask(uint64_t at, uint64_t n) { register uint64_t x0 __asm__("x0") = at; register uint64_t x1 __asm__("x1") = n; __asm__ volatile("brk #0x69" : "+r"(x0) : "r"(x1) : "memory", "cc"); return x0; }
static uint64_t ask_universal(uint64_t what, uint64_t at, uint64_t n) { register uint64_t x0 __asm__("x0") = at; register uint64_t x1 __asm__("x1") = n; register uint64_t x16 __asm__("x16") = what; __asm__ volatile("brk #0xf00d" : "+r"(x0) : "r"(x1), "r"(x16) : "memory", "cc"); return x0; }
/// From iOS 26 on a debugger has to make the memory ready at this moment. The words for that: "brk #0x69" with the place and the size, as UTM's QEMU asks (answered by our ios/App/jit.js, which leaves then), and "brk #0xf00d"
/// (x16: 1 make ready, 0 leave) of StikDebug's universal script, which answers the first one with a number of its own and does nothing. That one is asked for memory of the debugger's own making, as Henge and WindowsiOS do.
/// *x becomes that memory then. What was said is kept in "said", for the log and for the screen.
static char said[96]; static volatile uint64_t place;
static void prepare(uint64_t at, uint64_t n) {
    int m[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()}; struct kinfo_proc i = {0}; size_t l = sizeof i; place = at; if (sysctl(m, 4, &i, &l, NULL, 0) || !(i.kp_proc.p_flag & P_TRACED)) { snprintf(said, sizeof said, "no debugger is there"); return; }
    snprintf(said, sizeof said, "nobody has answered"); uint64_t r = ask(at, n); snprintf(said, sizeof said, "%llu MB at %llx, answer %llx", (unsigned long long)n >> 20, (unsigned long long)at, (unsigned long long)r); if (r == at) return;
    uint64_t own = ask_universal(1, 0, n); if (own && !(own & 0x3fff)) place = own; else r = ask_universal(1, at, n); snprintf(said, sizeof said, "%llu MB at %llx, universal script, answer %llx", (unsigned long long)n >> 20, (unsigned long long)at, (unsigned long long)(own ? own : r)); ask_universal(0, 0, 0); }
#else
static int guarded(void) { return 0; } static char said[1];
#endif

/// Whether a small program written at one place runs at the other: 0, the signal it fell with, or -1.
static int runs(void *x, void *w) {
    volatile int r = 0; int fell = sigsetjmp(back, 1); if (!fell) { careful(1); *(uint32_t *)w = 0x528d6000; ((uint32_t *)w)[1] = 0xd65f03c0; sys_icache_invalidate(x, 8); /* mov w0, #0x6b00; ret */ r = ((int (*)(void))x)(); } careful(0); return fell ? fell : r == 0x6b00 ? 0 : -1; }

/// Memory that is seen at two places: written at one, run at the other. From iOS 26 on it must not have been writable at either place before the debugger has made it ready (as in UTM's QEMU, tcg/region.c).
const char *dm_jit(size_t n, void **rx, void **rw) {
    static char no[220]; vm_prot_t a, b; const int late = guarded(); void *w = mmap(NULL, n, late ? PROT_READ | PROT_EXEC : PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (w == MAP_FAILED) { snprintf(no, sizeof no, "JIT: no memory: %s", strerror(errno)); return no; }
    vm_address_t x = 0; kern_return_t k = vm_remap(mach_task_self(), &x, n, 0, VM_FLAGS_ANYWHERE, mach_task_self(), (vm_address_t)w, FALSE, &a, &b, VM_INHERIT_NONE); if (k) { snprintf(no, sizeof no, "JIT: vm_remap: %s", mach_error_string(k)); munmap(w, n); return no; }
    if (mprotect((void *)x, n, PROT_READ | PROT_EXEC)) { snprintf(no, sizeof no, "JIT: mprotect: %s", strerror(errno)); munmap((void *)x, n); munmap(w, n); return no; }
#if TARGET_OS_IPHONE && !TARGET_OS_SIMULATOR
    if (late) {
        place = x; int fell = sigsetjmp(back, 1); if (!fell) { careful(1); prepare(x, n); } careful(0); fprintf(stderr, "JIT: %s%s\n", said, fell ? " (a signal)" : "");
        if (place != x) { munmap((void *)x, n); munmap(w, n); x = (vm_address_t)place; vm_address_t v = 0; k = vm_remap(mach_task_self(), &v, n, 0, VM_FLAGS_ANYWHERE, mach_task_self(), x, FALSE, &a, &b, VM_INHERIT_NONE); if (k) { snprintf(no, sizeof no, "JIT: vm_remap of the debugger's memory: %s", mach_error_string(k)); return no; } w = (void *)v; }
    }
#endif
    if (mprotect(w, n, PROT_READ | PROT_WRITE)) { snprintf(no, sizeof no, "JIT: mprotect: %s (%s)", strerror(errno), said); munmap((void *)x, n); munmap(w, n); return no; }
    const size_t last = n - 0x4000; int r = runs((void *)x, w), r2 = r ? 0 : runs((char *)x + last, (char *)w + last); if (r || r2) { snprintf(no, sizeof no, "JIT: what was written does not run: %d, at the end %d (%s)", r, r2, said); fprintf(stderr, "%s\n", no); munmap((void *)x, n); munmap(w, n); return no; }
    *rx = (void *)x, *rw = w; return NULL;
}

/// Memory that does not count for the app's limit where the system allows that (as in WindowsiOS, devices/winvirt.c). NULL: it does not.
void *dm_apart(size_t n) {
    vm_address_t at = 0; if (vm_allocate(mach_task_self(), &at, n, VM_FLAGS_ANYWHERE)) return NULL; enum { PIECE = 128 << 20, TAGGED = 0x2000, CREATE = 0x20000 };
    for (size_t o = 0; o < n; o += PIECE) {
        vm_size_t len = n - o < PIECE ? n - o : PIECE; memory_object_size_t got = len; mach_port_t e = MACH_PORT_NULL; vm_address_t to = at + o; kern_return_t k = mach_make_memory_entry_64(mach_task_self(), &got, 0, CREATE | TAGGED | VM_PROT_READ | VM_PROT_WRITE, &e, MACH_PORT_NULL);
        if (!k) k = mach_memory_entry_ownership(e, TASK_NULL, 1, 1); if (!k) k = vm_map(mach_task_self(), &to, len, 0, VM_FLAGS_OVERWRITE, e, 0, FALSE, VM_PROT_READ | VM_PROT_WRITE, VM_PROT_READ | VM_PROT_WRITE, VM_INHERIT_NONE);
        if (e) mach_port_deallocate(mach_task_self(), e); if (k) { fprintf(stderr, "the machine's memory counts for the app: %s\n", mach_error_string(k)); vm_deallocate(mach_task_self(), at, n); return NULL; }
    }
    return (void *)at;
}

/// What the app has cost so far: processor time in ns, wake-ups of the phone's processors, energy in nJ (0: the system does not tell), time of the graphics chip in ns.
int dm_power(uint64_t *o) {
    struct task_power_info_v2 v; mach_msg_type_number_t n = TASK_POWER_INFO_V2_COUNT; memset(&v, 0, sizeof v); if (task_info(mach_task_self(), TASK_POWER_INFO_V2, (task_info_t)&v, &n)) return 0;
    static mach_timebase_info_data_t t; if (!t.denom) mach_timebase_info(&t); o[0] = (v.cpu_energy.total_user + v.cpu_energy.total_system) * t.numer / t.denom; o[1] = v.cpu_energy.task_interrupt_wakeups; o[3] = v.gpu_energy.task_gpu_utilisation;
#if defined(__arm64__)
    o[2] = v.task_energy;
#endif
    return 1; }
void dm_threads(char *out, size_t size, double seconds) {
    enum { MOST = 256 }; static struct { uint64_t id, t; } old[MOST], now[MOST]; static int olds; struct { double k; char name[32]; } l[MOST]; int n = 0, c = 0; thread_act_array_t a; mach_msg_type_number_t m; *out = 0; if (task_threads(mach_task_self(), &a, &m)) return;
    for (mach_msg_type_number_t i = 0; i < m; i++) { thread_identifier_info_data_t d; thread_extended_info_data_t x; mach_msg_type_number_t k = THREAD_IDENTIFIER_INFO_COUNT, j = THREAD_EXTENDED_INFO_COUNT;
        if (n < MOST && !thread_info(a[i], THREAD_IDENTIFIER_INFO, (thread_info_t)&d, &k) && !thread_info(a[i], THREAD_EXTENDED_INFO, (thread_info_t)&x, &j)) { uint64_t t = x.pth_user_time + x.pth_system_time, was = 0; for (int q = 0; q < olds; q++) if (old[q].id == d.thread_id) was = old[q].t; now[n].id = d.thread_id, now[n++].t = t; if (t > was) { l[c].k = (double)(t - was) / 1e7 / seconds; x.pth_name[sizeof l[c].name - 1] = 0; strcpy(l[c].name, x.pth_name[0] ? x.pth_name : "a queue"); c++; } } mach_port_deallocate(mach_task_self(), a[i]); }
    vm_deallocate(mach_task_self(), (vm_address_t)a, m * sizeof *a); memcpy(old, now, sizeof old); olds = n; size_t at = 0; for (int r = 0; r < 12; r++) { int b = -1; for (int i = 0; i < c; i++) if (l[i].k >= 0.5 && (b < 0 || l[i].k > l[b].k)) b = i; if (b < 0 || at + 48 > size) break; at += (size_t)snprintf(out + at, size - at, "%s%s %.1f", r ? ", " : "", l[b].name, l[b].k); l[b].k = 0; }
}

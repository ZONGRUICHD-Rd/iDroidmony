// apple.c: what the engine needs of iOS (and macOS, where it is tried): executable memory, and memory for the machine
#include "board.h"
#include <TargetConditionals.h>
#include <errno.h>
#include <setjmp.h>
#include <signal.h>
#include <libkern/OSCacheControl.h>
#include <mach/mach.h>
#include <mach/mach_error.h>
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
/// (x16: 1 make ready, 0 leave) of StikDebug's universal script, which answers the first one with a number of its own and does nothing.
static void prepare(uint64_t at, uint64_t n) {
    int m[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()}; struct kinfo_proc i = {0}; size_t l = sizeof i; if (sysctl(m, 4, &i, &l, NULL, 0) || !(i.kp_proc.p_flag & P_TRACED)) { fprintf(stderr, "JIT: no debugger is there\n"); return; }
    uint64_t r = ask(at, n); fprintf(stderr, "JIT: %llu MB at %llx, the debugger's answer %llx\n", (unsigned long long)n >> 20, (unsigned long long)at, (unsigned long long)r); if (r == at) return;
    r = ask_universal(1, at, n); fprintf(stderr, "JIT: its universal script: %llx\n", (unsigned long long)r); ask_universal(0, 0, 0); }
#endif

/// Memory that is seen at two places: written at one, run at the other.
const char *dm_jit(size_t n, void **rx, void **rw) {
    static char no[160]; void *w = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (w == MAP_FAILED) return "no memory for JIT"; vm_address_t x = 0; vm_prot_t a, b;
    kern_return_t k = vm_remap(mach_task_self(), &x, n, 0, VM_FLAGS_ANYWHERE, mach_task_self(), (vm_address_t)w, FALSE, &a, &b, VM_INHERIT_NONE); if (k) { snprintf(no, sizeof no, "JIT: vm_remap: %s", mach_error_string(k)); munmap(w, n); return no; }
    if (mprotect((void *)x, n, PROT_READ | PROT_EXEC)) { snprintf(no, sizeof no, "JIT: mprotect: %s", strerror(errno)); munmap((void *)x, n); munmap(w, n); return no; }
#if TARGET_OS_IPHONE && !TARGET_OS_SIMULATOR
    if (guarded()) { int n0 = sigsetjmp(back, 1); if (!n0) { careful(1); prepare(x, n); } else fprintf(stderr, "JIT: nobody has answered: signal %d\n", n0); careful(0); }
#endif
    if (mprotect(w, n, PROT_READ | PROT_WRITE)) { snprintf(no, sizeof no, "JIT: mprotect: %s", strerror(errno)); return no; }
    *(uint32_t *)w = 0x528d6000; ((uint32_t *)w)[1] = 0xd65f03c0; sys_icache_invalidate((void *)x, 8); // mov w0, #0x6b00; ret
    int fell = sigsetjmp(back, 1); volatile int r = 0; if (!fell) { careful(1); r = ((int (*)(void))x)(); } careful(0);
    if (fell) { snprintf(no, sizeof no, "JIT: the memory was not made ready (signal %d)", fell); return no; } if (r != 0x6b00) return "JIT: what was written is not what runs";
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

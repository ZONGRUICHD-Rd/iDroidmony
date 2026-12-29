// apple.c: what the engine needs of iOS (and macOS, where it is tried): executable memory, and memory for the machine
#include "board.h"
#include <TargetConditionals.h>
#include <errno.h>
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

/// Memory that is seen at two places: written at one, run at the other. From iOS 26 on a debugger has to allow it at this moment: ios/App/jit.js answers the "brk #0x69" with the place and size, as UTM's QEMU asks for it too.
const char *dm_jit(size_t n, void **rx, void **rw) {
    static char no[160]; void *w = mmap(NULL, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (w == MAP_FAILED) return "no memory for JIT"; vm_address_t x = 0; vm_prot_t a, b;
    kern_return_t k = vm_remap(mach_task_self(), &x, n, 0, VM_FLAGS_ANYWHERE, mach_task_self(), (vm_address_t)w, FALSE, &a, &b, VM_INHERIT_NONE); if (k) { snprintf(no, sizeof no, "JIT: vm_remap: %s", mach_error_string(k)); munmap(w, n); return no; }
    if (mprotect((void *)x, n, PROT_READ | PROT_EXEC)) { snprintf(no, sizeof no, "JIT: mprotect: %s", strerror(errno)); munmap((void *)x, n); munmap(w, n); return no; }
#if TARGET_OS_IPHONE && !TARGET_OS_SIMULATOR
    if (__builtin_available(iOS 26, *)) { int m[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()}; struct kinfo_proc i = {0}; size_t l = sizeof i; if (!sysctl(m, 4, &i, &l, NULL, 0) && (i.kp_proc.p_flag & P_TRACED)) { register uint64_t x0 __asm__("x0") = x; register uint64_t x1 __asm__("x1") = n; __asm__ volatile("brk #0x69" : "+r"(x0) : "r"(x1) : "memory", "cc"); } }
#endif
    if (mprotect(w, n, PROT_READ | PROT_WRITE)) { snprintf(no, sizeof no, "JIT: mprotect: %s", strerror(errno)); return no; }
    *(uint32_t *)w = 0x528d6000; ((uint32_t *)w)[1] = 0xd65f03c0; sys_icache_invalidate((void *)x, 8); if (((int (*)(void))x)() != 0x6b00) return "JIT: what was written is not what runs"; // mov w0, #0x6b00; ret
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

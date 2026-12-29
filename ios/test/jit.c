// What QEMU does at its start, for jit.py: memory for programs, "brk #0x69" with its place and size; then it writes a program there through a second view and runs it.
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
extern kern_return_t mach_vm_remap(vm_map_t, mach_vm_address_t *, mach_vm_size_t, mach_vm_offset_t, int, vm_map_t, mach_vm_address_t, boolean_t, vm_prot_t *, vm_prot_t *, vm_inherit_t);
static volatile sig_atomic_t got; static void on(int n) { got = n; }
static void *beat(void *a) { for (;;) usleep(1000); return a; }
int main(int c, char **v) {
    int mb = c > 1 ? atoi(v[1]) : 256, bad = c > 2; size_t n = (size_t)mb << 20; pthread_t t; setvbuf(stdout, 0, _IOLBF, 0); signal(SIGUSR1, on);
    for (int i = 0; i < 3; i++) pthread_create(&t, 0, beat, 0);
    printf("ready %d\n", getpid()); getchar();
    kill(getpid(), SIGUSR1); for (int i = 0; i < 2000 && !got; i++) usleep(1000); printf("signal %d\n", (int)got);
    char *rx = mmap(0, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); if (rx == MAP_FAILED) return 2;
    if (bad) *(volatile int *)8 = 1; // a fault of its own
    register void *x0 __asm__("x0") = rx; register size_t x1 __asm__("x1") = n; __asm__ volatile("brk #0x69" : "+r"(x0) : "r"(x1) : "memory");
    size_t k = 0; for (size_t i = 0; i < n; i += 16384) k += rx[i] == 0x69; printf("prepared %zu of %zu\n", k, n / 16384); return k == n / 16384 ? 0 : 3;
}

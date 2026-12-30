// The virtual machine of the iOS app (ios/engine): what a program that uses it sees. One machine for each process.
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#pragma GCC visibility push(default)
typedef struct { const char *name, *path; int readonly; } DmDisk;
/// Four bytes for each dot, red first; pixels stay valid until the next call.
typedef void (*DmPicture)(void *me, const uint8_t *pixels, uint32_t width, uint32_t height, uint32_t stride);
typedef struct {
    const char *kernel, *initrd, *words;
    DmDisk disk[12]; int disks;
    int cpus, memory; // MB
    uint32_t width, height;
    void *ram; // memory for the machine that the program has got already, or NULL
    void *jit_rx, *jit_rw; size_t jit; // executable memory, a debugger's present, and where it is written; NULL: the engine asks the system
    const char *ports[2]; // sockets of the serial ports "ctl" and "snd"
    const char *serial; // a file for the kernel's messages
    DmPicture picture; void *me;
    const char *vulkan; // Vulkan drivers, one in a line, for drawing with the graphics chip: the first that works is taken; or NULL
    int stats; // seconds between figures on stderr, 0: none
} DmConfig;
/// NULL, or what went wrong.
const char *dm_create(const DmConfig *);
/// Runs the machine until it is switched off. 0: it switched itself off, 1: it asked to start again, 2: the engine gave up
int dm_run(void);
void dm_stop(void);
/// Holds the processors still (or lets them go on): iOS lets no app in the background use the graphics chip
void dm_hold(int on);
#ifdef __APPLE__
const char *dm_jit(size_t bytes, void **rx, void **rw);
void *dm_apart(size_t bytes);
#endif
#pragma GCC visibility pop
#ifdef __cplusplus
}
#endif

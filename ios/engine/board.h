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
/// One picture of several that lie on the screen: `row` bytes for each line, `format` HarmonyOS' number (3: 565, 11: RGBX, 12: RGBA, 34: 1010102, 39: half floats), colours multiplied by their opacity; `at` begins a page and `key` is never given
/// to other memory. flags 1: no picture, just `color` (red in the lowest byte, not multiplied); 2: its opacity does not count. dst: x, y, width, height on a screen of width x height; crop: the part of the picture.
typedef struct { void *at; size_t size; uint64_t key; uint32_t row, format, flags, color; int32_t dst[4], crop[4]; float alpha; } DmLayer;
/// `n` pictures, the lowest first. They stay as they are until dm_shown is told of a later frame. May not take long; `layer` is only there during the call.
typedef void (*DmLayers)(void *me, uint64_t frame, const DmLayer *layer, uint32_t n, uint32_t width, uint32_t height);
typedef struct {
    const char *kernel, *initrd, *words;
    DmDisk disk[12]; int disks;
    int cpus, memory; // MB
    uint32_t width, height;
    void *ram; // memory for the machine that the program has got already, or NULL
    void *jit_rx, *jit_rw; size_t jit; // executable memory, a debugger's present, and where it is written; NULL: the engine asks the system
    const char *ports[3]; // sockets of the serial ports "ctl", "snd" and "dev"
    const char *serial; // a file for the kernel's messages
    DmPicture picture; void *me;
    DmLayers layers; // if the program puts the pictures together itself, or NULL: then the machine does it, with its processors
    const char *vulkan; // Vulkan drivers, one in a line, for drawing with the graphics chip: the first that works is taken; or NULL
    int apart; // the graphics chip can use memory of dm_apart, too: the program has tried it
    int stats; // seconds between figures on stderr, 0: none
} DmConfig;
/// NULL, or what went wrong.
const char *dm_create(const DmConfig *);
/// Runs the machine until it is switched off. 0: it switched itself off, 1: it asked to start again, 2: the engine gave up
int dm_run(void);
void dm_stop(void);
/// Holds the processors still (or lets them go on): iOS lets no app in the background use the graphics chip
void dm_hold(int on);
/// How warm the phone is (iOS' thermalState, 0 to 3). When it is hot the machine's slower processors take the efficient cores only: otherwise iOS slows all of them down
void dm_heat(int level);
/// The program shows this frame now and has done with those before it: HarmonyOS may draw in their pictures again. kept 0: with this one, too
void dm_shown(uint64_t frame, int kept);
/// Memory that a program in the machine and the app both see: the resource of this number, or NULL. It stays from then on.
void *dm_shared(uint32_t id, size_t *size);
/// The same for a moment: `hold` goes to dm_give_back when it is over.
void *dm_borrow(uint32_t id, size_t *size, int *hold);
void dm_give_back(int hold);
/// What the app has cost the phone so far (apple.c): 0: not known.
enum { DM_POWER = 4 }; int dm_power(uint64_t *out);
/// The program's threads that took most of a processor since the last call, with how much (%); "" if the system does not tell.
void dm_threads(char *out, size_t n, double seconds);
#ifdef __APPLE__
const char *dm_jit(size_t bytes, void **rx, void **rw);
void *dm_apart(size_t bytes);
#endif
#pragma GCC visibility pop
#ifdef __cplusplus
}
#endif

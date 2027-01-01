// The machine's devices that the engine did not have, or had for other systems (ios/engine).
#pragma once
#include "disk.h"
#include "virtio.h"
#include "board.h"
typedef struct DmBlk DmBlk; DmBlk *dm_blk(HvMachine *, HvPcie *, const DmDisk *); void dm_blk_poll(DmBlk *); void dm_blk_sync(DmBlk *);
typedef struct DmConsole DmConsole; DmConsole *dm_console(HvMachine *, HvPcie *, const char *const names[3], const char *const paths[3]); void dm_console_poll(DmConsole *);
typedef struct DmGpu DmGpu; DmGpu *dm_gpu(HvMachine *, HvPcie *, uint32_t w, uint32_t h, DmPicture, DmLayers, void *me, int venus); void dm_gpu_shown(DmGpu *, uint64_t frame, int kept); void *dm_gpu_shared(DmGpu *, uint32_t id, size_t *size); void *dm_gpu_borrow(DmGpu *, uint32_t id, size_t *size, int *hold);
void dm_rng(HvMachine *, HvPcie *);
/// big: how many of the processors, the first ones, are fast; 0 if they are all alike
uint8_t *dm_tree(int cpus, int big, uint64_t ram, uint64_t size, uint64_t initrd, uint64_t initrd_size, const char *words, size_t *len);
/// The machine's memory as the board lays it out
enum { DM_IRQ_UART = 33, DM_IRQ_RTC = 34, DM_IRQ_PCI = 48 };
#define DM_GICD 0x08000000ull
#define DM_ITS 0x08080000ull
#define DM_GICR 0x080a0000ull
#define DM_UART 0x09000000ull
#define DM_RTC 0x09010000ull
#define DM_MMIO 0x10000000ull
#define DM_MMIO_SIZE 0x2eff0000ull
#define DM_RAM 0x40000000ull
#define DM_ECAM 0x4010000000ull
#define DM_HIGH 0x8000000000ull
#define DM_HIGH_SIZE 0x8000000000ull

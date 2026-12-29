// venus.h: the guest's Vulkan calls on the real graphics chip: what gpu.c uses of venus.c
#pragma once
#include <stddef.h>
#include <stdint.h>
enum { VENUS = 4 }; // the kind of virtio-gpu's contexts
/// Starts it with the Vulkan driver at `path`; `reached`: the chip has come to a fence, told by any thread. 0: not possible
int dm_venus(const char *path, void *me, void (*reached)(void *me, uint32_t ctx, uint32_t ring, uint64_t fence));
/// The driver's rows of pictures the processor can read are multiples of so many bytes: for 8888, 565, 1010102 and half floats
void dm_venus_rows(uint32_t rows[4]);
uint32_t dm_venus_abilities(void *to); // NULL: only their length
int dm_venus_context(uint32_t ctx, const char *name); void dm_venus_end(uint32_t ctx);
int dm_venus_submit(uint32_t ctx, void *words, uint32_t bytes);
int dm_venus_fence(uint32_t ctx, uint32_t ring, uint64_t fence);
/// Memory for a resource: `blob` names memory the context has asked Vulkan for, 0: just memory. Its number, or -1
int dm_venus_memory(uint32_t ctx, uint32_t id, uint64_t blob, uint64_t size, uint32_t flags, uint32_t *how);
int dm_venus_take(uint32_t ctx, uint32_t id, int memory); void dm_venus_leave(uint32_t ctx, uint32_t id);
// Memory by number, counted: this process' own, which can be seen at several places
int dm_mem_new(size_t size); void *dm_mem_at(int n); size_t dm_mem_size(int n); int dm_mem_again(int n); void dm_mem_done(int n);
int dm_mem_show(int n, void *at, size_t size); // also at a place that is there already

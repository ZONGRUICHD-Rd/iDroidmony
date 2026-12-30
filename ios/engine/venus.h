// venus.h: the guest's Vulkan calls on the real graphics chip: what gpu.c uses of venus.c
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum { VENUS = 4 }; // the kind of virtio-gpu's contexts
/// Loads the Vulkan driver at `path`. Its rows of pictures that the processor can read are multiples of so many bytes: for 565, 8888 and half floats. 0: it is of no use
int dm_venus_driver(const char *path, uint32_t rows[5]);
/// Starts it with that driver; `reached`: the chip has come to a fence, told by any thread
int dm_venus(void *me, void (*reached)(void *me, uint32_t ctx, uint32_t ring, uint64_t fence));
uint32_t dm_venus_abilities(void *to); // NULL: only their length
int dm_venus_context(uint32_t ctx, const char *name); void dm_venus_end(uint32_t ctx);
int dm_venus_submit(uint32_t ctx, void *words, uint32_t bytes);
int dm_venus_fence(uint32_t ctx, uint32_t ring, uint64_t fence);
/// Memory for a resource: `blob` names memory the context has asked Vulkan for, 0: just memory. Its number, or -1
int dm_venus_memory(uint32_t ctx, uint32_t id, uint64_t blob, uint64_t size, uint32_t flags, uint32_t *how);
int dm_venus_take(uint32_t ctx, uint32_t id, int memory); void dm_venus_leave(uint32_t ctx, uint32_t id);
bool dm_warm_reads(void); // whether texts for Metal go through pixel_fetch (pixel.h)
void dm_warm(void); // Metal's shaders of earlier runs, made in the background (warm.m); before the driver is used
void dm_venus_tale(void); // what has become of the last pipelines, for the log
// Memory by number, counted: this process' own, which can be seen at several places
int dm_mem_new(size_t size); void dm_mem_apart(int on); /* large pieces need not count for the app's limit (dm_apart): only where Metal has been seen to take such memory */ void *dm_mem_at(int n); size_t dm_mem_size(int n); uint64_t dm_mem_key(int n); /* a number no other memory ever has */ int dm_mem_again(int n); void dm_mem_done(int n);
int dm_mem_show(int n, void *at, size_t size); // also at a place that is there already

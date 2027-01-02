// venus.c: the guest's Vulkan calls on the real graphics chip: the Venus part of virglrenderer (https://gitlab.freedesktop.org/virgl/virglrenderer) as UTM keeps it for Apple's systems (https://github.com/utmapp/virglrenderer),
// MIT, changed by venus.patch and built in (engine.sh), without its OpenGL half and its server; everything happens in this process. And the memory that the guest and the chip share.
#include "venus.h"
#include "vkr_common.h"
#include "vkr_library.h"
#include "vkr_renderer.h"
#include <dlfcn.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach/mach.h>
#endif
// ---- memory ----
typedef struct { uint8_t *at; size_t size; int uses, file; uint64_t key; } Mem; static Mem *mems; static int nmems; static pthread_mutex_t mm = PTHREAD_MUTEX_INITIALIZER; static uint64_t total;
static int apart; void dm_mem_apart(int on) { apart = on; }
#ifdef __APPLE__
extern kern_return_t mach_memory_entry_ownership(mem_entry_name_port_t, task_t, int, int);
/// As dm_apart (apple.c), in one piece: 0 if the system does not give it.
static vm_address_t away(size_t size) { memory_object_size_t got = size; mach_port_t e = MACH_PORT_NULL; vm_address_t at = 0; kern_return_t k = mach_make_memory_entry_64(mach_task_self(), &got, 0, 0x20000 | 0x2000 | VM_PROT_READ | VM_PROT_WRITE, &e, MACH_PORT_NULL); if (!k && got < size) k = KERN_FAILURE; if (!k) k = mach_memory_entry_ownership(e, TASK_NULL, 1, 1);
    if (!k) k = vm_map(mach_task_self(), &at, size, 0, VM_FLAGS_ANYWHERE, e, 0, FALSE, VM_PROT_READ | VM_PROT_WRITE, VM_PROT_READ | VM_PROT_WRITE, VM_INHERIT_NONE); if (e) mach_port_deallocate(mach_task_self(), e); return k ? 0 : at; }
#endif
int dm_mem_new(size_t size) {
    size_t page = 0x4000; size = (size + page - 1) & ~(page - 1); if (!size) return -1; Mem m = {.size = size, .uses = 1, .file = -1};
#ifdef __APPLE__
    vm_address_t a = apart && size >= 1 << 20 ? away(size) : 0; if (!a && vm_allocate(mach_task_self(), &a, size, VM_FLAGS_ANYWHERE | VM_MAKE_TAG(88))) return -1; m.at = (uint8_t *)a;
#else
    m.file = memfd_create("graphics", MFD_CLOEXEC); if (m.file < 0) return -1; if (ftruncate(m.file, (off_t)size) || (m.at = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, m.file, 0)) == MAP_FAILED) { close(m.file); return -1; }
#endif
    pthread_mutex_lock(&mm); int n = 0; while (n < nmems && mems[n].uses) n++; if (n == nmems) { int cap = nmems ? 2 * nmems : 1024; Mem *p = realloc(mems, (size_t)cap * sizeof *mems); if (!p) { pthread_mutex_unlock(&mm);
#ifdef __APPLE__
        vm_deallocate(mach_task_self(), (vm_address_t)m.at, m.size);
#else
        munmap(m.at, m.size); close(m.file);
#endif
        return -1; } mems = p; nmems = cap; memset(mems + n, 0, (size_t)(nmems - n) * sizeof *mems); } static uint64_t keys; m.key = ++keys; mems[n] = m; total += size; pthread_mutex_unlock(&mm); return n; }
static Mem mem(int n) { Mem m = {0}; pthread_mutex_lock(&mm); if (n >= 0 && n < nmems) m = mems[n]; pthread_mutex_unlock(&mm); return m; }
void *dm_mem_at(int n) { return mem(n).at; } size_t dm_mem_size(int n) { return mem(n).size; } uint64_t dm_mem_key(int n) { return mem(n).key; }
int dm_mem_again(int n) { int ok = 0; pthread_mutex_lock(&mm); if (n >= 0 && n < nmems && mems[n].uses > 0) mems[n].uses++, ok = 1; pthread_mutex_unlock(&mm); return ok ? n : -1; }
void dm_mem_done(int n) { Mem m = {0}; pthread_mutex_lock(&mm); if (n >= 0 && n < nmems && mems[n].uses > 0 && !--mems[n].uses) m = mems[n], total -= m.size, memset(&mems[n], 0, sizeof m); pthread_mutex_unlock(&mm); if (!m.at) return;
#ifdef __APPLE__
    vm_deallocate(mach_task_self(), (vm_address_t)m.at, m.size);
#else
    munmap(m.at, m.size); close(m.file);
#endif
}
int dm_mem_show(int n, void *at, size_t size) { Mem m = mem(n); if (!m.at || size > m.size) return -1;
#ifdef __APPLE__
    vm_address_t a = (vm_address_t)at; vm_prot_t now, most; return vm_remap(mach_task_self(), &a, size, 0, VM_FLAGS_FIXED | VM_FLAGS_OVERWRITE, mach_task_self(), (vm_address_t)m.at, FALSE, &now, &most, VM_INHERIT_NONE) ? -1 : 0;
#else
    return mmap(at, size, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, m.file, 0) == MAP_FAILED ? -1 : 0;
#endif
}
// ---- Vulkan ---- the driver itself, without the loader
static PFN_vkGetInstanceProcAddr driver;
bool vkr_library_load(struct vulkan_library *l) { l->handle = (void *)1; l->GetInstanceProcAddr = driver; return driver != NULL; } void vkr_library_unload(struct vulkan_library *l) { l->handle = NULL; l->GetInstanceProcAddr = NULL; } void vkr_library_preload_icd(void) {}
bool vkr_library_has_portability_enumeration(PFN_vkEnumerateInstanceExtensionProperties f) { (void)f; return false; }
static void *who; static void (*tell)(void *, uint32_t, uint32_t, uint64_t); static void retire(uint32_t ctx, uint32_t ring, uint64_t fence) { tell(who, ctx, ring, fence); }
static void words(enum virgl_log_level_flags level, const char *s, void *me) { (void)me; static int said; if (level >= VIRGL_LOG_LEVEL_INFO && said++ < 300) { size_t n = strlen(s); fprintf(stderr, "graphics: %s%s", s, n && s[n - 1] == '\n' ? "" : "\n"); } }
static int look(uint32_t rows[5]);
int dm_venus(void *me, void (*reached)(void *, uint32_t, uint32_t, uint64_t)) { who = me, tell = reached; static const struct vkr_renderer_callbacks c = {.debug_logger = words, .retire_fence = retire}; return vkr_renderer_init(VKR_RENDERER_THREAD_SYNC | VKR_RENDERER_ASYNC_FENCE_CB, &c); }
static int reads; int dm_reads(void) { return reads; } // pixel.h: MoltenVK keeps the names of a shader, others do not
int dm_venus_driver(const char *path, uint32_t rows[5]) {
#ifdef __APPLE__
    dm_warm();
#endif
    void *l = dlopen(path, RTLD_NOW | RTLD_LOCAL); if (!l) { fprintf(stderr, "graphics: %s\n", dlerror()); return 0; } driver = (PFN_vkGetInstanceProcAddr)dlsym(l, "vk_icdGetInstanceProcAddr"); if (!driver) driver = (PFN_vkGetInstanceProcAddr)dlsym(l, "vkGetInstanceProcAddr"); if (!driver) { fprintf(stderr, "graphics: no driver at %s\n", path); return 0; }
    VkResult (*level)(uint32_t *) = (VkResult(*)(uint32_t *))dlsym(l, "vk_icdNegotiateLoaderICDInterfaceVersion"); uint32_t v = 5; if (level) level(&v);
#ifdef __APPLE__
    reads = strstr(path, "MoltenVK") && dm_warm_reads();
#else
    reads = getenv("DM_READS") != NULL; // for a test: the names only, nothing makes use of them
#endif
    if (look(rows)) return 1; driver = NULL; return 0; }
static int look(uint32_t rows[5]) {
    memset(rows, 0, 20); VkApplicationInfo a = {VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1}; VkInstanceCreateInfo c = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &a}; VkInstance i; PFN_vkCreateInstance make = (PFN_vkCreateInstance)driver(NULL, "vkCreateInstance"); VkResult r = make ? make(&c, NULL, &i) : VK_ERROR_INITIALIZATION_FAILED; if (r) { fprintf(stderr, "graphics: no Vulkan: %d\n", r); return 0; }
#define I(n) ((PFN_##n)driver(i, #n))
    uint32_t n = 1; VkPhysicalDevice p; r = I(vkEnumeratePhysicalDevices)(i, &n, &p); if (r < 0 || !n) { fprintf(stderr, "graphics: no chip: %d\n", r); I(vkDestroyInstance)(i, NULL); return 0; } VkPhysicalDeviceProperties is; I(vkGetPhysicalDeviceProperties)(p, &is); fprintf(stderr, "graphics: %s, Vulkan %u.%u.%u\n", is.deviceName, VK_VERSION_MAJOR(is.apiVersion), VK_VERSION_MINOR(is.apiVersion), VK_VERSION_PATCH(is.apiVersion));
    float one = 1; VkDeviceQueueCreateInfo q = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1, .pQueuePriorities = &one}; VkDeviceCreateInfo dc = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &q}; VkDevice d; r = I(vkCreateDevice)(p, &dc, NULL, &d); if (r) { fprintf(stderr, "graphics: no device: %d\n", r); I(vkDestroyInstance)(i, NULL); return 0; }
    static const VkFormat f[5] = {VK_FORMAT_R5G6B5_UNORM_PACK16, VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_R16G16B16A16_SFLOAT, VK_FORMAT_G8_B8R8_2PLANE_420_UNORM, VK_FORMAT_G10X6_B10X6R10X6_2PLANE_420_UNORM_3PACK16};
    static const uint32_t bytes[5] = {2, 4, 8, 1, 2}, wide[] = {1, 7, 33, 100, 129, 480, 720, 1035, 1206, 1320, 2048}; for (int k = 0; k < 5; k++) for (int j = 0; j < 11; j++) { int film = k > 2; uint32_t w = film ? (wide[j] + 1) & ~1u : wide[j]; /* the pictures of films: brightness, then the colours */ VkImageCreateInfo m = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = VK_IMAGE_TYPE_2D, .format = f[k], .extent = {w, 720, 1}, .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_LINEAR, .usage = VK_IMAGE_USAGE_SAMPLED_BIT | (film ? 0 : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT)}; VkImage g;
        r = I(vkCreateImage)(d, &m, NULL, &g); if (r) { fprintf(stderr, "graphics: format %d in rows: %d\n", f[k], r); break; } VkImageSubresource s = {film ? VK_IMAGE_ASPECT_PLANE_0_BIT : VK_IMAGE_ASPECT_COLOR_BIT, 0, 0}; VkSubresourceLayout o, o2; I(vkGetImageSubresourceLayout)(d, g, &s, &o); if (film) { s.aspectMask = VK_IMAGE_ASPECT_PLANE_1_BIT; I(vkGetImageSubresourceLayout)(d, g, &s, &o2); if (wide[j] == 1206 || o2.rowPitch != o.rowPitch) fprintf(stderr, "graphics: a film's picture of %ux720 (format %d): rows of %u and %u bytes, colours at %d\n", w, f[k], (unsigned)o.rowPitch, (unsigned)o2.rowPitch, (int)(o2.offset - o.rowPitch * 720)); } I(vkDestroyImage)(d, g, NULL); uint32_t row = (uint32_t)o.rowPitch, need = w * bytes[k]; if (!j) rows[k] = row; while (rows[k] < 4096 && (need + rows[k] - 1) / rows[k] * rows[k] < row) rows[k] *= 2; if ((need + rows[k] - 1) / rows[k] * rows[k] != row) fprintf(stderr, "graphics: a row of %u dots of format %d has %u bytes\n", w, f[k], row); }
    fprintf(stderr, "graphics: rows of %u, %u, %u bytes, films %u, %u\n", rows[0], rows[1], rows[2], rows[3], rows[4]); I(vkDestroyDevice)(d, NULL); I(vkDestroyInstance)(i, NULL); return rows[1] != 0; }
void dm_venus_tale(void) { vkr_tale(0); vkr_shown_tale(); }
uint32_t dm_venus_abilities(void *to) { return (uint32_t)vkr_get_capset(to, 0); }
int dm_venus_context(uint32_t ctx, const char *name) { return vkr_renderer_create_context(ctx, VENUS, (uint32_t)strlen(name), name) ? 0 : -1; } void dm_venus_end(uint32_t ctx) { vkr_renderer_destroy_context(ctx); }
int dm_venus_submit(uint32_t ctx, void *w, uint32_t n) { return vkr_renderer_submit_cmd(ctx, w, n) ? 0 : -1; }
int dm_venus_fence(uint32_t ctx, uint32_t ring, uint64_t fence) { return vkr_renderer_submit_fence(ctx, VIRGL_RENDERER_FENCE_FLAG_MERGEABLE, ring, fence) ? 0 : -1; }
int dm_venus_memory(uint32_t ctx, uint32_t id, uint64_t blob, uint64_t size, uint32_t flags, uint32_t *how) { enum virgl_resource_fd_type t; int n; struct virgl_resource_vulkan_info i; *how = VIRGL_RENDERER_MAP_CACHE_CACHED; if (!blob) return dm_mem_new(size); return vkr_renderer_create_resource(ctx, id, blob, size, flags, &t, &n, how, &i) && t == VIRGL_RESOURCE_FD_SHM ? n : -1; }
int dm_venus_take(uint32_t ctx, uint32_t id, int n) { return vkr_renderer_import_resource(ctx, id, VIRGL_RESOURCE_FD_SHM, n, dm_mem_size(n)) ? 0 : -1; } void dm_venus_leave(uint32_t ctx, uint32_t id) { vkr_renderer_destroy_resource(ctx, id); }

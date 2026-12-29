// Stands for libdrm in the Vulkan drivers of the virtual machine. There is one graphics card at most, the machine's own (virtio-gpu): what Mesa's Venus asks of it is here. Everything about screens finds none.
// Also two functions HarmonyOS' C library does not have, for code that never runs.
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <xf86drm.h>
int drmIoctl(int f,unsigned long r,void*a){ int k; do k=ioctl(f,(int)r,a); while(k<0&&(errno==EINTR||errno==EAGAIN)); return k; }
#define CARD "/dev/dri/renderD128"
int drmGetDevices2(uint32_t flags,drmDevicePtr*o,int max){ (void)flags; if(access(CARD,R_OK|W_OK))return 0; if(!o||max<1)return 1; // the card, its names and its numbers in one piece
  struct { drmDevice d; char*names[DRM_NODE_MAX]; drmPciBusInfo bus; drmPciDeviceInfo is; }*c=calloc(1,sizeof*c); if(!c)return -ENOMEM; c->d.nodes=c->names; c->names[DRM_NODE_PRIMARY]="/dev/dri/card0"; c->names[DRM_NODE_RENDER]=CARD; c->d.available_nodes=1<<DRM_NODE_RENDER; c->d.bustype=DRM_BUS_PCI; c->d.businfo.pci=&c->bus; c->d.deviceinfo.pci=&c->is; c->is.vendor_id=0x1af4; c->is.device_id=0x1050; *o=&c->d; return 1; }
void drmFreeDevices(drmDevicePtr*d,int n){ for(int i=0;i<n;i++){ free(d[i]); d[i]=0; } } void drmFreeDevice(drmDevicePtr*d){ drmFreeDevices(d,1); }
drmVersionPtr drmGetVersion(int f){ struct { drmVersion v; char name[32]; }*c=calloc(1,sizeof*c); struct drm_version v={.name_len=31,.name=c?c->name:0}; if(!c||drmIoctl(f,DRM_IOCTL_VERSION,&v)){ free(c); return 0; } c->v.version_major=v.version_major; c->v.version_minor=v.version_minor; c->v.version_patchlevel=v.version_patchlevel; c->v.name=c->name; c->v.name_len=(int)strlen(c->name); c->v.date=c->v.desc=""; return &c->v; }
void drmFreeVersion(drmVersionPtr v){ free(v); }
int drmGetCap(int f,uint64_t c,uint64_t*o){ struct drm_get_cap a={.capability=c}; int r=drmIoctl(f,DRM_IOCTL_GET_CAP,&a); if(!r)*o=a.value; return r; }
int drmCloseBufferHandle(int f,uint32_t h){ struct drm_gem_close a={.handle=h}; return drmIoctl(f,DRM_IOCTL_GEM_CLOSE,&a); }
int drmPrimeHandleToFD(int f,uint32_t h,uint32_t fl,int*o){ struct drm_prime_handle a={.handle=h,.flags=fl,.fd=-1}; int r=drmIoctl(f,DRM_IOCTL_PRIME_HANDLE_TO_FD,&a); if(!r)*o=a.fd; return r; }
int drmPrimeFDToHandle(int f,int fd,uint32_t*o){ struct drm_prime_handle a={.fd=fd}; int r=drmIoctl(f,DRM_IOCTL_PRIME_FD_TO_HANDLE,&a); if(!r)*o=a.handle; return r; }
// what the kernel waits for and signals
int drmSyncobjCreate(int f,uint32_t fl,uint32_t*o){ struct drm_syncobj_create a={.flags=fl}; int r=drmIoctl(f,DRM_IOCTL_SYNCOBJ_CREATE,&a); if(!r)*o=a.handle; return r; }
int drmSyncobjDestroy(int f,uint32_t h){ struct drm_syncobj_destroy a={.handle=h}; return drmIoctl(f,DRM_IOCTL_SYNCOBJ_DESTROY,&a); }
static int out(int f,uint32_t h,uint32_t fl,int*o){ struct drm_syncobj_handle a={.handle=h,.flags=fl,.fd=-1}; int r=drmIoctl(f,DRM_IOCTL_SYNCOBJ_HANDLE_TO_FD,&a); if(!r)*o=a.fd; return r; }
static int in(int f,int fd,uint32_t fl,uint32_t*h){ struct drm_syncobj_handle a={.handle=*h,.flags=fl,.fd=fd}; int r=drmIoctl(f,DRM_IOCTL_SYNCOBJ_FD_TO_HANDLE,&a); if(!r)*h=a.handle; return r; }
int drmSyncobjHandleToFD(int f,uint32_t h,int*o){ return out(f,h,0,o); } int drmSyncobjExportSyncFile(int f,uint32_t h,int*o){ return out(f,h,DRM_SYNCOBJ_HANDLE_TO_FD_FLAGS_EXPORT_SYNC_FILE,o); }
int drmSyncobjFDToHandle(int f,int fd,uint32_t*h){ *h=0; return in(f,fd,0,h); } int drmSyncobjImportSyncFile(int f,uint32_t h,int fd){ return in(f,fd,DRM_SYNCOBJ_FD_TO_HANDLE_FLAGS_IMPORT_SYNC_FILE,&h); }
int drmSyncobjWait(int f,uint32_t*h,unsigned n,int64_t t,unsigned fl,uint32_t*first){ struct drm_syncobj_wait a={.handles=(uintptr_t)h,.timeout_nsec=t,.count_handles=n,.flags=fl}; int r=drmIoctl(f,DRM_IOCTL_SYNCOBJ_WAIT,&a)?-errno:0; if(first)*first=a.first_signaled; return r; }
int drmSyncobjTimelineWait(int f,uint32_t*h,uint64_t*p,unsigned n,int64_t t,unsigned fl,uint32_t*first){ struct drm_syncobj_timeline_wait a={.handles=(uintptr_t)h,.points=(uintptr_t)p,.timeout_nsec=t,.count_handles=n,.flags=fl}; int r=drmIoctl(f,DRM_IOCTL_SYNCOBJ_TIMELINE_WAIT,&a)?-errno:0; if(first)*first=a.first_signaled; return r; }
static int all(int f,unsigned long c,const uint32_t*h,uint32_t n){ struct drm_syncobj_array a={.handles=(uintptr_t)h,.count_handles=n}; return drmIoctl(f,c,&a); }
int drmSyncobjReset(int f,const uint32_t*h,uint32_t n){ return all(f,DRM_IOCTL_SYNCOBJ_RESET,h,n); } int drmSyncobjSignal(int f,const uint32_t*h,uint32_t n){ return all(f,DRM_IOCTL_SYNCOBJ_SIGNAL,h,n); }
static int points(int f,unsigned long c,const uint32_t*h,uint64_t*p,uint32_t n,uint32_t fl){ struct drm_syncobj_timeline_array a={.handles=(uintptr_t)h,.points=(uintptr_t)p,.count_handles=n,.flags=fl}; return drmIoctl(f,c,&a); }
int drmSyncobjTimelineSignal(int f,const uint32_t*h,uint64_t*p,uint32_t n){ return points(f,DRM_IOCTL_SYNCOBJ_TIMELINE_SIGNAL,h,p,n,0); } int drmSyncobjQuery2(int f,uint32_t*h,uint64_t*p,uint32_t n,uint32_t fl){ return points(f,DRM_IOCTL_SYNCOBJ_QUERY,h,p,n,fl); }
int drmSyncobjTransfer(int f,uint32_t dh,uint64_t dp,uint32_t sh,uint64_t sp,uint32_t fl){ struct drm_syncobj_transfer a={.src_handle=sh,.dst_handle=dh,.src_point=sp,.dst_point=dp,.flags=fl}; return drmIoctl(f,DRM_IOCTL_SYNCOBJ_TRANSFER,&a); }
#define AS(t,n) t no_##n(void) __asm__(#n); t no_##n(void) // the header knows them with their arguments
#define NONE(n) AS(int,n){ return 0; }
#define NO(n) AS(int,n){ errno=ENODEV; return -1; }
#define NIL(n) AS(void*,n){ return 0; }
NONE(drmGetDevices) NONE(drmIsMaster) NONE(drmHandleEvent) NONE(drmDevicesEqual)
NO(drmAuthMagic) NO(drmSetMaster) NO(drmDropMaster) NO(drmModeAddFB2WithModifiers) NO(drmModeRmFB) NO(drmCrtcGetSequence) NO(drmCrtcQueueSequence) NO(drmSetClientCap) NO(drmGetDevice2) NO(drmGetDevice) NO(drmGetDeviceFromDevId)
NO(drmModeAtomicAddProperty) NO(drmModeAtomicCommit) NO(drmModeConnectorSetProperty) NO(drmModeCreatePropertyBlob) NONE(drmModeAtomicFree) NONE(drmModeFreeConnector) NONE(drmModeFreeCrtc) NONE(drmModeFreeEncoder) NONE(drmModeFreeObjectProperties) NONE(drmModeFreePlane) NONE(drmModeFreePlaneResources) NONE(drmModeFreeProperty) NONE(drmModeFreePropertyBlob) NONE(drmModeFreeResources)
NIL(drmGetDeviceNameFromFd2) NIL(drmGetRenderDeviceNameFromFd) NIL(drmGetFormatModifierName) NIL(drmModeAtomicAlloc) NIL(drmModeGetConnector) NIL(drmModeGetConnectorCurrent) NIL(drmModeGetCrtc) NIL(drmModeGetEncoder) NIL(drmModeGetPlane) NIL(drmModeGetPlaneResources) NIL(drmModeGetProperty) NIL(drmModeGetPropertyBlob) NIL(drmModeGetResources) NIL(drmModeObjectGetProperties)
NONE(pthread_cancel) NONE(pthread_setcanceltype)

// Stands for libdrm in the Vulkan driver of the virtual machine: HarmonyOS' programs see no graphics card there, so all that lists or asks one finds none. Only drmIoctl does its work: dma-bufs are asked with it.
// Also two functions HarmonyOS' C library does not have, for code that never runs without a card.
#include <errno.h>
#include <sys/ioctl.h>
int drmIoctl(int f,unsigned long r,void*a){ int k; do k=ioctl(f,(int)r,a); while(k<0&&(errno==EINTR||errno==EAGAIN)); return k; }
#define NONE(n) int n(void){ return 0; }
#define NO(n) int n(void){ errno=ENODEV; return -1; }
#define NIL(n) void*n(void){ return 0; }
NONE(drmGetDevices2) NONE(drmGetDevices) NONE(drmIsMaster) NONE(drmFreeDevices) NONE(drmFreeDevice) NONE(drmHandleEvent) NONE(drmDevicesEqual) NONE(drmFreeVersion)
NO(drmAuthMagic) NO(drmCrtcGetSequence) NO(drmCrtcQueueSequence) NO(drmGetCap) NO(drmSetClientCap) NO(drmGetDevice2) NO(drmGetDevice) NO(drmGetDeviceFromDevId) NO(drmSyncobjDestroy) NO(drmSyncobjFDToHandle) NO(drmSyncobjSignal) NO(drmPrimeFDToHandle) NO(drmPrimeHandleToFD) NO(drmCloseBufferHandle)
NO(drmModeAtomicAddProperty) NO(drmModeAtomicCommit) NO(drmModeConnectorSetProperty) NO(drmModeCreatePropertyBlob) NONE(drmModeAtomicFree) NONE(drmModeFreeConnector) NONE(drmModeFreeCrtc) NONE(drmModeFreeEncoder) NONE(drmModeFreeObjectProperties) NONE(drmModeFreePlane) NONE(drmModeFreePlaneResources) NONE(drmModeFreeProperty) NONE(drmModeFreePropertyBlob) NONE(drmModeFreeResources)
NIL(drmGetVersion) NIL(drmGetDeviceNameFromFd2) NIL(drmGetRenderDeviceNameFromFd) NIL(drmGetFormatModifierName) NIL(drmModeAtomicAlloc) NIL(drmModeGetConnector) NIL(drmModeGetConnectorCurrent) NIL(drmModeGetCrtc) NIL(drmModeGetEncoder) NIL(drmModeGetPlane) NIL(drmModeGetPlaneResources) NIL(drmModeGetProperty) NIL(drmModeGetPropertyBlob) NIL(drmModeGetResources) NIL(drmModeObjectGetProperties)
NONE(pthread_cancel) NONE(pthread_setcanceltype)

// The other end of drivers/display, drivers/audio (protocol/disp.h, pcm.h): what native/screen.cc is on Android. Pictures lie in dma-bufs of the kernel's heap; the finished ones are put together
// here and handed to QEMU's virtio-gpu. With Droidmony's own engine nothing is put together here: it is told which pictures lie where, and the iPhone's graphics chip does it (give(), protocol/layers.h). The colours stay in HarmonyOS' order (red first), though virtio-gpu calls it "blue first": the app knows it (ios/App/Engine/Screen.swift).
#include "host.h"
#include "phone.h"
#include "../../protocol/disp.h"
#include "../../protocol/layers.h"
#include <drm/drm.h>
#include <drm/drm_mode.h>
#include <drm/virtgpu_drm.h>
#include <linux/dma-heap.h>
#include <linux/futex.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <stddef.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/un.h>
#include <time.h>
#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <set>
#include <thread>
volatile uint64_t frames; volatile int asleep; bool layers;
static uint64_t now(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return (uint64_t)t.tv_sec*1000000000ull+(uint64_t)t.tv_nsec; }
static int W,H,HZ,DPI;
// ---- the panel ----
static struct Panel{ int fd=-1; uint32_t fb=0; uint32_t*p=nullptr; size_t row=0; } panel; static std::mutex pm;
static int xioctl(int f,unsigned long r,void*a){ int k; do k=ioctl(f,(int)r,a); while(k<0&&(errno==EINTR||errno==EAGAIN)); return k; }
bool screen_open(int w,int h,int hz,int dpi){ W=w; H=h; HZ=hz; DPI=dpi; int f=-1; for(int i=0;i<50&&f<0;i++){ f=open("/dev/dri/card0",O_RDWR|O_CLOEXEC); if(f<0)usleep(100000); } if(f<0){ say("no display: %s",strerror(errno)); return false; }
  uint32_t crtcs[8],conns[8],encs[8]; drm_mode_card_res r{}; r.crtc_id_ptr=(uint64_t)crtcs; r.connector_id_ptr=(uint64_t)conns; r.encoder_id_ptr=(uint64_t)encs; r.count_crtcs=r.count_connectors=r.count_encoders=8; if(xioctl(f,DRM_IOCTL_MODE_GETRESOURCES,&r)||!r.count_crtcs||!r.count_connectors){ say("display: no resources"); return false; }
  drm_mode_get_connector c{}; c.connector_id=conns[0]; xioctl(f,DRM_IOCTL_MODE_GETCONNECTOR,&c); std::vector<drm_mode_modeinfo> modes(c.count_modes+1); drm_mode_get_connector d{}; d.connector_id=conns[0]; d.modes_ptr=(uint64_t)modes.data(); d.count_modes=c.count_modes; if(xioctl(f,DRM_IOCTL_MODE_GETCONNECTOR,&d)||!d.count_modes){ say("display: no picture sizes"); return false; }
  const drm_mode_modeinfo*m=nullptr; for(uint32_t i=0;i<d.count_modes;i++)if(modes[i].hdisplay==w&&modes[i].vdisplay==h){ m=&modes[i]; break; } if(!m){ m=&modes[0]; W=m->hdisplay; H=m->vdisplay; say("display: %dx%d is not possible, %dx%d instead",w,h,W,H); }
  drm_mode_create_dumb b{}; b.width=(uint32_t)W; b.height=(uint32_t)H; b.bpp=32; if(xioctl(f,DRM_IOCTL_MODE_CREATE_DUMB,&b)){ say("display: memory: %s",strerror(errno)); return false; } drm_mode_fb_cmd2 a{}; a.width=b.width; a.height=b.height; a.pixel_format=0x34325258; /* XR24 */ a.handles[0]=b.handle; a.pitches[0]=b.pitch; if(xioctl(f,DRM_IOCTL_MODE_ADDFB2,&a)){ say("display: picture: %s",strerror(errno)); return false; }
  drm_mode_map_dumb q{}; q.handle=b.handle; if(xioctl(f,DRM_IOCTL_MODE_MAP_DUMB,&q))return false; void*p=mmap(nullptr,b.size,PROT_READ|PROT_WRITE,MAP_SHARED,f,(off_t)q.offset); if(p==MAP_FAILED)return false; memset(p,0,b.size);
  drm_mode_crtc s{}; s.crtc_id=crtcs[0]; s.fb_id=a.fb_id; s.set_connectors_ptr=(uint64_t)&conns[0]; s.count_connectors=1; s.mode=*m; s.mode_valid=1; if(xioctl(f,DRM_IOCTL_MODE_SETCRTC,&s)){ say("display: %s",strerror(errno)); return false; } panel.fd=f; panel.fb=a.fb_id; panel.p=(uint32_t*)p; panel.row=b.pitch/4; say("display: %dx%d",W,H); return true; }
static void flush(int y0,int y1){ if(panel.fd<0||y0>=y1)return; drm_clip_rect c{0,(unsigned short)y0,(unsigned short)W,(unsigned short)y1}; drm_mode_fb_dirty_cmd d{}; d.fb_id=panel.fb; d.num_clips=1; d.clips_ptr=(uint64_t)&c; xioctl(panel.fd,DRM_IOCTL_MODE_DIRTYFB,&d); }

// ---- pictures ---- a dma-buf is known everywhere by the number of its file
struct Pic{ uint8_t*p; size_t n; uint32_t id=0; /* the engine's number for it, 0: it does not see it */ ~Pic(){ munmap(p,n); } }; typedef std::shared_ptr<Pic> P; static std::map<uint64_t,P> pics; static std::mutex bm;
static P pic(uint64_t ino){ std::lock_guard<std::mutex> g(bm); auto i=pics.find(ino); return i==pics.end()?nullptr:i->second; }
/** Memory of the engine's that the graphics chip sees, too (ios/engine/gpu.c). Only programs of Venus may ask for some, so this passes for one; with a row of orders of its own (1), whose fences say when a picture has left the screen. */
static int card(){ static int g=[]{ int f=open("/dev/dri/renderD128",O_RDWR|O_CLOEXEC); drm_virtgpu_context_set_param c[2]={{VIRTGPU_CONTEXT_PARAM_CAPSET_ID,4},{VIRTGPU_CONTEXT_PARAM_NUM_RINGS,2}}; drm_virtgpu_context_init i{}; i.num_params=2; i.ctx_set_params=(uint64_t)c; if(f>=0&&ioctl(f,(int)DRM_IOCTL_VIRTGPU_CONTEXT_INIT,&i)){ close(f); f=-1; } if(f<0)say("graphics: no memory: %s",strerror(errno)); return f; }(); return g; }
static int shared(size_t n,uint32_t*id){ int g=card(); if(g<0)return -1;
  drm_virtgpu_resource_create_blob b{}; b.blob_mem=VIRTGPU_BLOB_MEM_HOST3D; b.blob_flags=VIRTGPU_BLOB_FLAG_USE_MAPPABLE|VIRTGPU_BLOB_FLAG_USE_SHAREABLE; b.size=(n+16383)&~(size_t)16383; if(xioctl(g,DRM_IOCTL_VIRTGPU_RESOURCE_CREATE_BLOB,&b))return -1; drm_prime_handle p{}; p.handle=b.bo_handle; p.flags=DRM_CLOEXEC|DRM_RDWR; p.fd=-1; int r=xioctl(g,DRM_IOCTL_PRIME_HANDLE_TO_FD,&p); drm_gem_close q{}; q.handle=b.bo_handle; xioctl(g,DRM_IOCTL_GEM_CLOSE,&q); if(id)*id=b.res_handle; return r?-1:p.fd; }
int screen_shared(size_t n,uint32_t*id){ return shared(n,id); }
static int heap(size_t n,uint32_t*id=nullptr){ static bool chip=access("/dev/dma_heap/system",F_OK)!=0; if(chip||(id&&layers)){ int f=shared(n,id); if(chip||f>=0)return f; if(id)*id=0; } static int h=open("/dev/dma_heap/system",O_RDONLY|O_CLOEXEC); dma_heap_allocation_data a{}; a.len=(n+4095)&~(size_t)4095; a.fd_flags=O_RDWR|O_CLOEXEC; return h<0||ioctl(h,(int)DMA_HEAP_IOCTL_ALLOC,&a)?-1:(int)a.fd; }

static inline uint32_t half(uint16_t h){ int e=h>>10&31; if(h&0x8000||!e)return 0; float f=ldexpf((float)((h&1023)|1024),e-25); f=f>=1?1:f<=.0031308f?f*12.92f:1.055f*powf(f,1/2.4f)-.055f; return (uint32_t)(f*255+.5f); }
/** One dot as red, green, blue, opacity, from the lowest byte on. */
static inline uint32_t dot(const uint8_t*r,int x,uint32_t f){ switch(f){ case 3:{ uint16_t v; memcpy(&v,r+2*x,2); uint32_t a=v>>11,b=v>>5&63,c=v&31; return (a<<3|a>>2)|(b<<2|b>>4)<<8|(c<<3|c>>2)<<16|0xff000000; } case 34:{ uint32_t v; memcpy(&v,r+4*x,4); return (v>>2&255)|(v>>12&255)<<8|(v>>22&255)<<16|(v>>30)*85u<<24; } case 39:{ uint16_t v[4]; memcpy(v,r+8*x,8); int a=v[3]>=0x3c00?255:(int)(half(v[3])); return half(v[0])|half(v[1])<<8|half(v[2])<<16|(uint32_t)a<<24; } default:{ uint32_t v; memcpy(&v,r+4*x,4); return v; } } }
/** Colours that are already multiplied by their opacity, over what is there. */
static inline uint32_t over(uint32_t s,uint32_t d,uint32_t al){ if(al<256){ uint32_t rb=((s&0xff00ff)*al>>8)&0xff00ff,ga=((s>>8&0xff00ff)*al)&0xff00ff00; s=rb|ga; } uint32_t a=s>>24; if(a==255)return s; if(!s)return d; uint32_t k=256-a-(a>>7); uint32_t rb=((d&0xff00ff)*k>>8)&0xff00ff,ga=((d>>8&0xff00ff)*k)&0xff00ff00; return s+(rb|ga); }
uint32_t screen_number(int fd,size_t n){ struct stat st; if(fd<0||fstat(fd,&st))return 0; P b=pic(st.st_ino); return b&&b->n>=n?b->id:0; }
static uint32_t stride_of(const DLayer&,const Pic&);
static std::mutex sm; static std::map<uint64_t,uint32_t> strides;
static void draw(const DLayer&d,bool first){ int x0=std::max(0,d.dst[0]),y0=std::max(0,d.dst[1]),x1=std::min(W,d.dst[0]+d.dst[2]),y1=std::min(H,d.dst[1]+d.dst[3]); if(x0>=x1||y0>=y1)return; uint32_t al=(uint32_t)(d.alpha*256+.5f); if(al>256)al=256; if(!al)return;
  if(d.flags&1){ uint32_t c=d.color,a=c>>24,v=(c&255)*a/255|((c>>8&255)*a/255)<<8|((c>>16&255)*a/255)<<16|a<<24; for(int y=y0;y<y1;y++){ uint32_t*o=panel.p+(size_t)y*panel.row; for(int x=x0;x<x1;x++)o[x]=over(v,o[x],al); } return; }
  P b=pic(d.ino); if(!b){ static int said; if(said++<10)say("unknown picture %llu",(unsigned long long)d.ino); return; } uint32_t st; { std::lock_guard<std::mutex> g(sm); st=strides[d.ino]; } uint32_t bpp=d_bpp(d.fmt); int cw=d.crop[2]>0?d.crop[2]:d.dst[2],ch=d.crop[3]>0?d.crop[3]:d.dst[3]; int mw=(int)(st/bpp),mh=(int)(b->n/st); const uint32_t turn=d.flags>>2&3; bool same=!turn&&cw==d.dst[2]&&ch==d.dst[3],solid=d.flags&2||d.fmt==11||d.fmt==3||first;
  if(turn){ /* the picture is turned clockwise by so many quarters: which of its dots comes to lie here */ for(int y=y0;y<y1;y++){ uint32_t*o=panel.p+(size_t)y*panel.row; for(int x=x0;x<x1;x++){ int64_t a=x-d.dst[0],b_=y-d.dst[1],w=d.dst[2],h=d.dst[3],u,v; if(turn==1){ u=b_*cw/h; v=ch-1-a*ch/w; } else if(turn==2){ u=cw-1-a*cw/w; v=ch-1-b_*ch/h; } else { u=cw-1-b_*cw/h; v=a*ch/w; } u+=d.crop[0]; v+=d.crop[1]; if(u<0||u>=mw||v<0||v>=mh)continue; uint32_t c=dot(b->p+(size_t)v*st,(int)u,d.fmt); o[x]=over(solid?c|0xff000000:c,o[x],al); } } return; }
  uint32_t sx=(uint32_t)(((uint64_t)cw<<16)/(uint32_t)d.dst[2]),sy=(uint32_t)(((uint64_t)ch<<16)/(uint32_t)d.dst[3]);
  for(int y=y0;y<y1;y++){ int v=d.crop[1]+(same?y-d.dst[1]:(int)((uint64_t)(uint32_t)(y-d.dst[1])*sy>>16)); if(v<0||v>=mh)continue; const uint8_t*r=b->p+(size_t)v*st; uint32_t*o=panel.p+(size_t)y*panel.row; int u0=d.crop[0]+x0-d.dst[0];
    if(same&&(d.fmt==11||d.fmt==12)&&u0>=0&&u0+x1-x0<=mw){ const uint32_t*q=(const uint32_t*)r+u0; if(solid&&al==256)memcpy(o+x0,q,(size_t)(x1-x0)*4); else for(int x=x0;x<x1;x++,q++)o[x]=over(solid?*q|0xff000000:*q,o[x],al); continue; }
    for(int x=x0;x<x1;x++){ int u=d.crop[0]+(same?x-d.dst[0]:(int)((uint64_t)(uint32_t)(x-d.dst[0])*sx>>16)); if(u<0||u>=mw)continue; uint32_t c=dot(r,u,d.fmt); o[x]=over(solid?c|0xff000000:c,o[x],al); } } }
// ---- those who ask ----
static bool put(int s,const DMsg&m,int fd,int how=0){ iovec v={(void*)&m,D_HEAD}; alignas(8) char c[CMSG_SPACE(4)]; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; if(fd>=0){ memset(c,0,sizeof c); h.msg_control=c; h.msg_controllen=CMSG_SPACE(4); cmsghdr*q=CMSG_FIRSTHDR(&h); q->cmsg_level=SOL_SOCKET; q->cmsg_type=SCM_RIGHTS; q->cmsg_len=CMSG_LEN(4); memcpy(CMSG_DATA(q),&fd,4); } return sendmsg(s,&h,MSG_NOSIGNAL|how)==(ssize_t)D_HEAD; }
static int get(int s,DMsg&m,int*fds){ iovec v={&m,sizeof m}; alignas(8) char c[CMSG_SPACE(4*(D_MAXL+1))]; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; h.msg_control=c; h.msg_controllen=sizeof c; ssize_t r; do r=recvmsg(s,&h,MSG_CMSG_CLOEXEC); while(r<0&&errno==EINTR); if(r<(ssize_t)D_HEAD)return -1; int n=0; for(cmsghdr*q=CMSG_FIRSTHDR(&h);q;q=CMSG_NXTHDR(&h,q))if(q->cmsg_type==SCM_RIGHTS){ int k=(int)((q->cmsg_len-CMSG_LEN(0))/4); for(int i=0;i<k;i++){ int f; memcpy(&f,CMSG_DATA(q)+4*i,4); if(n<=D_MAXL)fds[n++]=f; else close(f); } } return n; }
static int comp=-1; static std::mutex cm; static void tell(uint32_t type,uint64_t seq){ std::lock_guard<std::mutex> g(cm); if(comp<0)return; DMsg m; memset(&m,0,D_HEAD); m.type=type; m.seq=seq; put(comp,m,-1,type==D_VSYNC?MSG_DONTWAIT:0); }
/** What wakes HarmonyOS for each picture and hands it on must not wait for a turn (urgent() in groups.h). */
static void first(){ sched_param p{2}; if(syscall(SYS_sched_setscheduler,0,SCHED_RR|0x40000000,&p))setpriority(PRIO_PROCESS,(id_t)syscall(SYS_gettid),-8); }
/** Whether HarmonyOS wants to hear the beats: it listens to some, then counts by itself, and nobody has to wake up for them. */
static struct { std::mutex m; std::condition_variable c; bool on=true; } heard;
static void hear_beats(bool on){ { std::lock_guard<std::mutex> l(heard.m); heard.on=on; } heard.c.notify_one(); }
static void beats(){ first(); uint64_t len=1000000000ull/(uint64_t)HZ,t=now(); for(;;){ { std::unique_lock<std::mutex> l(heard.m); if(!heard.on){ heard.c.wait(l,[]{ return heard.on; }); uint64_t n=now(); if(n>t)t+=(n-t)/len*len; /* in step with those before */ } } t+=len; uint64_t n=now(); if(t<n)t=n; timespec x={(time_t)(t/1000000000),(long)(t%1000000000)}; clock_nanosleep(CLOCK_MONOTONIC,TIMER_ABSTIME,&x,nullptr); tell(D_VSYNC,t); } }
// ---- without copying ----
/** Those that wait until the pictures before them are free. */
static struct { std::mutex m; std::condition_variable c; std::deque<std::pair<int,uint64_t>> q; } leaves;
static void leaving(){ first(); for(;;){ std::pair<int,uint64_t> x; { std::unique_lock<std::mutex> l(leaves.m); leaves.c.wait(l,[]{ return !leaves.q.empty(); }); x=leaves.q.front(); leaves.q.pop_front(); } pollfd p={x.first,POLLIN,0}; poll(&p,1,3000); close(x.first); tell(D_DONE,x.second); } }
/** Tells the engine which pictures lie where; false if it does not see one of them. */
static bool give(const DMsg&m){ if(!layers||m.n>DM_LAYERS_MOST)return false; DmShownList s; memset(&s,0,sizeof s); s.word=DM_LAYERS; s.version=1; s.width=(uint32_t)W; s.height=(uint32_t)H;
  for(uint32_t i=0;i<m.n;i++){ const DLayer&d=m.l[i]; DmShownLayer&o=s.l[s.n]; if(d.dst[2]<=0||d.dst[3]<=0||d.alpha<=0)continue; memcpy(o.dst,d.dst,16); memcpy(o.crop,d.crop,16); if(o.crop[2]<=0)o.crop[2]=o.dst[2]; if(o.crop[3]<=0)o.crop[3]=o.dst[3]; o.alpha=d.alpha; o.format=d.fmt; o.flags=(d.flags&15)|(i?0:2); o.color=d.color; if(!(d.flags&1)){ P b=pic(d.ino); if(!b||!b->id)return false; o.id=b->id; std::lock_guard<std::mutex> g(sm); o.row=strides[d.ino]; } s.n++; }
  drm_virtgpu_execbuffer x{}; x.flags=VIRTGPU_EXECBUF_RING_IDX|VIRTGPU_EXECBUF_FENCE_FD_OUT; x.ring_idx=1; x.command=(uint64_t)&s; x.size=(uint32_t)(DM_LAYERS_HEAD+s.n*sizeof(DmShownLayer)); x.fence_fd=-1; if(xioctl(card(),DRM_IOCTL_VIRTGPU_EXECBUFFER,&x)){ static int said; if(said++<5)say("graphics: list of pictures: %s",strerror(errno)); return false; }
  { std::lock_guard<std::mutex> g(leaves.m); if(static bool on;!on){ on=true; std::thread(leaving).detach(); } leaves.q.push_back({x.fence_fd,m.seq}); } leaves.c.notify_one(); return true; }
static void show(DMsg&m,int*fds,int nf){ for(int i=0;i<nf;i++){ pollfd q={fds[i],POLLIN,0}; poll(&q,1,3000); close(fds[i]); } if(m.n>D_MAXL)m.n=D_MAXL; bool given=give(m); if(!given){ std::lock_guard<std::mutex> g(pm); if(panel.p){ bool whole=m.n&&!(m.l[0].flags&1)&&m.l[0].dst[0]<=0&&m.l[0].dst[1]<=0&&m.l[0].dst[0]+m.l[0].dst[2]>=W&&m.l[0].dst[1]+m.l[0].dst[3]>=H; if(!whole)for(int y=0;y<H;y++)memset(panel.p+(size_t)y*panel.row,0,(size_t)W*4); for(uint32_t i=0;i<m.n;i++)draw(m.l[i],i==0); flush(0,H); } } if(!frames++){ say("first picture: %u layers%s",m.n,given?", put together by the phone":""); app_event("picture"); } if(!given)tell(D_DONE,m.seq); }
static void alloc(int s,DMsg&m,std::set<uint64_t>&mine){ size_t n=((m.size+4095)&~4095ull)+D_META; uint32_t id=0; int f=m.size&&m.size<1ull<<31?heap(n,&id):-1; if(f>=0){ struct stat st; void*p=fstat(f,&st)?MAP_FAILED:mmap(nullptr,n,PROT_READ|PROT_WRITE,MAP_SHARED,f,0); if(p==MAP_FAILED){ close(f); f=-1; } else { auto b=std::make_shared<Pic>(); b->p=(uint8_t*)p; b->n=n; b->id=id; { std::lock_guard<std::mutex> g(bm); pics[st.st_ino]=b; } { std::lock_guard<std::mutex> g(sm); strides[st.st_ino]=m.stride; } m.seq=st.st_ino; mine.insert(st.st_ino); } } if(f<0)say("no memory for a picture of %dx%d (%llu bytes): %s",m.w,m.h,(unsigned long long)m.size,strerror(errno)); put(s,m,f); if(f>=0)close(f); }
static void drop(uint64_t ino){ { std::lock_guard<std::mutex> g(bm); pics.erase(ino); } std::lock_guard<std::mutex> g(sm); strides.erase(ino); }

// ---- sound ---- the clock takes the samples out of the driver's memory and hands them to the app
struct Snd{ DRing*r=nullptr; size_t len=0; uint32_t rate,ch,fmt,fb,part,id; std::atomic<bool> stop{false}; std::thread t; bool mic=false; };
static void feed(Snd*q){ setpriority(PRIO_PROCESS,(id_t)syscall(SYS_gettid),-12); DRing*r=q->r; const uint8_t*d=(uint8_t*)r+4096; std::vector<uint8_t> b(20+(size_t)q->part*q->fb); uint32_t skips=0; bool on=false; uint64_t t=now(); const uint64_t len=(uint64_t)q->part*1000000000ull/q->rate;
  while(!q->stop){ t+=len/(uint64_t)slow; /* sound is heard in real time */ uint64_t n=now(); if(t+500000000ull<n)t=n; timespec x={(time_t)(t/1000000000),(long)(t%1000000000)}; clock_nanosleep(CLOCK_MONOTONIC,TIMER_ABSTIME,&x,nullptr); uint32_t sk=__atomic_load_n(&r->skips,__ATOMIC_ACQUIRE),rd=r->rd; if(sk!=skips){ skips=sk; if((int)(r->skip-rd)>0)rd=r->skip; on=false; }
    uint32_t have=__atomic_load_n(&r->wr,__ATOMIC_ACQUIRE)-rd,want=q->part; bool last=__atomic_load_n(&r->last,__ATOMIC_ACQUIRE); if(!on&&(have+q->part>=r->fill||(have&&last)))on=true; if(on&&have){ uint32_t k=std::min(have,want),got=0; while(got<k){ uint32_t a=rd%r->cap,c=std::min(k-got,r->cap-a); memcpy(&b[20+(size_t)got*q->fb],d+(size_t)a*q->fb,(size_t)c*q->fb); got+=c; rd+=c; } uint32_t head[5]={0x4d43504du,q->id,q->rate,q->ch|q->fmt<<8,k*q->fb}; memcpy(b.data(),head,20); app_sound(b.data(),20+(size_t)k*q->fb); if(k<want)on=false; } else on=false;
    __atomic_store_n(&r->rd,rd,__ATOMIC_RELEASE); __atomic_add_fetch(&r->tick,1,__ATOMIC_RELEASE); syscall(SYS_futex,&r->tick,FUTEX_WAKE,1,nullptr,nullptr,0); } }
static void sound_end(Snd*q){ if(!q)return; if(q->mic)phone_deaf(q->id); q->stop=true; if(q->t.joinable())q->t.join(); if(q->r)munmap(q->r,q->len); delete q; }
static Snd*sound(int s,DMsg&m){ static std::atomic<uint32_t> ids; Snd*q=nullptr; int fd=-1; uint32_t bytes=m.fmt==1?2:m.fmt==3?3:4; const bool mic=m.type==D_MIC; if(m.w>=8000&&m.w<=384000&&m.h>0&&m.h<=8&&m.fmt>=1&&m.fmt<=4&&m.stride==bytes*(uint32_t)m.h){ uint32_t cap=1024; while(cap<(uint32_t)m.w/(mic?2:4))cap*=2; size_t len=4096+(size_t)cap*m.stride; fd=memfd_create("msh sound",MFD_CLOEXEC); void*p=fd>=0&&!ftruncate(fd,(off_t)len)?mmap(nullptr,len,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0):MAP_FAILED;
    if(p!=MAP_FAILED){ q=new Snd; q->r=(DRing*)p; q->len=len; q->rate=(uint32_t)m.w; q->ch=(uint32_t)m.h; q->fmt=m.fmt; q->fb=m.stride; q->part=m.n&&m.n<=cap/8?m.n:cap/8; q->id=++ids; q->r->cap=cap; q->r->fill=q->part*4; q->r->hw=q->part*3; q->mic=mic; if(!mic)q->t=std::thread(feed,q); else if(!phone_hear(q->id,q->r,q->rate,q->ch,q->fmt,q->fb)){ say("no sound from the microphone"); q->mic=false; sound_end(q); q=nullptr; } } } m.size=q?q->len:0; put(s,m,q?fd:-1); if(fd>=0)close(fd); return q; }

static void serve(int s){ auto m=std::make_unique<DMsg>(); int fds[D_MAXL+1]; std::set<uint64_t> mine; Snd*snd=nullptr; for(;;){ int n=get(s,*m,fds); if(n<0)break; bool go=true; switch(m->type){ case D_ALLOC:alloc(s,*m,mine); break; case D_PLAIN:{ int f=heap(m->size); put(s,*m,f); if(f>=0)close(f); break; } case D_POWER:asleep=m->n!=0; app_event("asleep %d",(int)asleep); break; case D_AUDIO: case D_MIC:sound_end(snd); snd=sound(s,*m); break;
      case D_VIDEO:phone_video(s,*m,n?fds[0]:-1); go=false; break; /* where there is no decoder HarmonyOS decodes by itself */ case D_CAMERA:phone_camera(s); go=false; break; case D_VIBRATOR:phone_vibrator(s); go=false; break; case D_SENSOR:phone_sensors(s); go=false; break; case D_LIGHT:phone_light(m->n); break; case D_WIFI:go=false; break; case D_VSYNC:hear_beats(m->n!=0); break; case D_FREE:mine.erase(m->seq); drop(m->seq); break; case D_SHOW:show(*m,fds,n); continue; case D_DISPLAY:m->type=D_HELLO; m->w=W; m->h=H; m->hz=HZ; m->dpi=DPI; put(s,*m,-1); first(); { std::lock_guard<std::mutex> g(cm); comp=s; } hear_beats(true); say("display driver connected"); break; default:break; } for(int i=0;i<n;i++)close(fds[i]); if(!go)break; }
  { std::lock_guard<std::mutex> g(cm); if(comp==s)comp=-1; } sound_end(snd); close(s); if(!mine.empty()){ sleep(20); for(auto i:mine)drop(i); } } // a program has ended with pictures of its own, which may be on the screen for a moment yet
static uint64_t the_magic;
static void door(int l){ for(;;){ int s=accept4(l,nullptr,nullptr,SOCK_CLOEXEC); if(s<0){ if(errno!=EINTR&&errno!=ECONNABORTED&&errno!=EMFILE)return; usleep(10000); continue; } std::thread(serve,s).detach(); } }
/** The address is the one the runtime makes of MSHDISP (runtime/sys.cc, sun()), with the number of this run of HarmonyOS in it. */
bool screen_listen(uint64_t magic){ static bool on; static int old=-1; if(old>=0){ shutdown(old,SHUT_RDWR); close(old); } int l=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC,0); sockaddr_un a{}; a.sun_family=AF_UNIX; a.sun_path[1]='m'; for(int i=0;i<8;i++)a.sun_path[2+i]="0123456789abcdef"[magic>>(60-4*i)&15]; size_t k=strlen(MSHDISP); memcpy(a.sun_path+10,MSHDISP,k); if(bind(l,(sockaddr*)&a,(socklen_t)(offsetof(sockaddr_un,sun_path)+10+k))||listen(l,64)){ say("listen: %s",strerror(errno)); close(l); return false; } old=l; the_magic=magic; std::thread(door,l).detach(); if(!on){ on=true; std::thread(beats).detach(); } return true; }
void screen_forget(){ { std::lock_guard<std::mutex> g(bm); pics.clear(); } { std::lock_guard<std::mutex> g(sm); strides.clear(); } frames=0; asleep=0; std::lock_guard<std::mutex> g(pm); if(panel.p){ for(int y=0;y<H;y++)memset(panel.p+(size_t)y*panel.row,0,(size_t)W*4); flush(0,H); } }

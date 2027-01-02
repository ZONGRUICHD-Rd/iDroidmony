// The phone's own parts for HarmonyOS' drivers: vibration, sensors, flashlight, camera, microphone, brightness, the video chip; and files on their way in and out. What native/screen.cc and native/camera.cc do with Android's
// means is asked of the app here (protocol/phone.h, ios/App/Phone.swift). Drivers talk to it as they do on Android (protocol/disp.h and the others): each connection has a thread of its own (serve() in screen.cc).
#include "host.h"
#include "phone.h"
#include "../../protocol/cam.h"
#include "../../protocol/phone.h"
#include "../../protocol/sen.h"
#include "../../protocol/vib.h"
#include <linux/dma-buf.h>
#include <linux/futex.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <condition_variable>
#include <deque>
#include <memory>
#include <mutex>
#include <set>
#include <thread>
static int line=-1; static uint64_t now(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return (uint64_t)t.tv_sec*1000000000ull+(uint64_t)t.tv_nsec; }
static void ring(uint32_t*p){ __atomic_add_fetch(p,1,__ATOMIC_RELEASE); syscall(SYS_futex,p,FUTEX_WAKE,64,nullptr,nullptr,0); }
// ---- the line ----
/** `k`: how much has gone. Once a part has, the rest gets thirty seconds: while iOS lets the app sleep the clock here goes on. */
static bool send_all(const void*p,size_t n,size_t&k){ int late=0; while(k<n){ pollfd q={line,POLLOUT,0}; int r=poll(&q,1,3000); if(!r&&k&&++late<10)continue; if(r<0&&errno==EINTR)continue; if(r<=0||!(q.revents&POLLOUT))return false; ssize_t w=write(line,(const char*)p+k,n-k); if(w<=0){ if(w<0&&(errno==EINTR||errno==EAGAIN))continue; return false; } k+=(size_t)w; } return true; }
/** False if the app does not listen. Half a message would spoil all that follow, so nothing more is sent after one. */
bool phone_tell(uint32_t kind,uint32_t id,const void*p,size_t n,const void*p2,size_t n2){ static std::mutex m; static bool broken; if(line<0)return false; PhoneHead h={PH_MAGIC,kind,id,(uint32_t)(n+n2)}; std::string b((char*)&h,sizeof h); b.append((const char*)p,n); b.append((const char*)p2,n2); std::lock_guard<std::mutex> g(m); if(broken)return false; pollfd q={line,POLLOUT,0}; if(poll(&q,1,2000)<=0||!(q.revents&POLLOUT))return false; size_t k=0; if(send_all(b.data(),b.size(),k))return true; broken=k>0; if(broken)say("the app does not take what concerns the phone's parts"); return false; }
struct Ask{ bool there=false; std::string s; }; static std::mutex am; static std::condition_variable ac; static std::map<uint32_t,Ask*> asks; static std::atomic<uint32_t> numbers{1};
bool phone_ask(uint32_t kind,const void*p,size_t n,std::string&o,int limit,const void*p2,size_t n2){ Ask a; uint32_t id=numbers++; { std::lock_guard<std::mutex> g(am); asks[id]=&a; } bool ok=phone_tell(kind,id,p,n,p2,n2); std::unique_lock<std::mutex> l(am); if(ok)ac.wait_for(l,std::chrono::milliseconds(limit),[&]{ return a.there; }); asks.erase(id); if(!a.there)return false; o.swap(a.s); return true; }
template<class T,class U> static bool ask(uint32_t kind,const T&q,U&a,int limit=5000){ std::string o; if(!phone_ask(kind,&q,sizeof q,o,limit,nullptr,0)||o.size()!=sizeof a)return false; memcpy(&a,o.data(),sizeof a); return true; }

// ---- memory that the app sees, too ---- kept for the next one who needs some: the app may write into it until it has heard that it is no longer wanted
struct Both{ uint32_t id; uint8_t*p; size_t n; }; static std::mutex bothm; static std::vector<Both> spare;
static bool both(size_t n,Both&b){ if(!layers)return false; { std::lock_guard<std::mutex> g(bothm); for(size_t i=0;i<spare.size();i++)if(spare[i].n==n){ b=spare[i]; spare.erase(spare.begin()+(long)i); return true; } } uint32_t id=0; int f=screen_shared(n,&id); if(f<0||!id)return false; void*p=mmap(nullptr,n,PROT_READ|PROT_WRITE,MAP_SHARED,f,0); close(f); if(p==MAP_FAILED)return false; b={id,(uint8_t*)p,n}; return true; }
static void both_done(const Both&b){ std::lock_guard<std::mutex> g(bothm); spare.push_back(b); }

// ---- vibration, brightness ----
void phone_vibrator(int s){ static std::atomic<int> many; many++; VibMsg q; while(recv(s,&q,sizeof q,0)==(ssize_t)sizeof q)phone_tell(PH_VIBRATE,0,&q,sizeof q); if(!--many){ memset(&q,0,sizeof q); q.op=VIB_STOP; phone_tell(PH_VIBRATE,0,&q,sizeof q); } }
void phone_light(uint32_t v){ static std::atomic<uint32_t> was{~0u}; if(was.exchange(v)!=v)phone_tell(PH_LIGHT,0,&v,4); }
// ---- sensors ----
static std::mutex sm; static std::set<int> sensing;
void phone_sensors(int s){ { std::lock_guard<std::mutex> g(sm); sensing.insert(s); } SenCmd q; while(recv(s,&q,sizeof q,0)==(ssize_t)sizeof q){ if(q.op==SEN_LIST){ std::string o; if(!phone_ask(PH_SENSORS,nullptr,0,o)||o.empty())o.assign(1,0); if(o.size()>SEN_MAX*sizeof(SenInfo))o.resize(SEN_MAX*sizeof(SenInfo)); send(s,o.data(),o.size(),MSG_NOSIGNAL); } else phone_tell(PH_SENSOR,0,&q,sizeof q); }
  bool last; { std::lock_guard<std::mutex> g(sm); sensing.erase(s); last=sensing.empty(); } if(last){ q={SEN_RESET,0,0,0}; phone_tell(PH_SENSOR,0,&q,sizeof q); } }
static void sensed(const std::string&b){ if(b.size()!=sizeof(SenEv))return; SenEv e; memcpy(&e,b.data(),sizeof e); e.timestamp=(i64_)now(); std::lock_guard<std::mutex> g(sm); for(int s:sensing)send(s,&e,sizeof e,MSG_NOSIGNAL|MSG_DONTWAIT); }

// ---- the camera ---- the app lays its pictures into memory both see; here they are copied into the driver's, which waits with a futex: that does not work in memory of the graphics card
struct Cam{ std::mutex m; uint32_t id; CShm*s=nullptr; size_t len=0; Both b{}; PhoneCamera is{}; bool on=true; }; static std::mutex cm; static std::map<uint32_t,std::shared_ptr<Cam>> cams;
static std::shared_ptr<Cam> cam(uint32_t id){ std::lock_guard<std::mutex> g(cm); auto i=cams.find(id); return i==cams.end()?nullptr:i->second; }
static void frame(uint32_t id,const std::string&b){ auto c=cam(id); if(!c||b.size()!=4)return; uint32_t slot; memcpy(&slot,b.data(),4); { std::lock_guard<std::mutex> g(c->m); if(c->on&&c->s&&slot<(uint32_t)c->is.slots){ CShm*m=c->s; uint32_t last=m->newest; for(uint32_t k=0;k<C_FRAMES;k++)if(k!=last&&!__atomic_load_n(&m->f[k].busy,__ATOMIC_SEQ_CST)){
        __atomic_add_fetch(&m->f[k].seq,1,__ATOMIC_SEQ_CST); if(!__atomic_load_n(&m->f[k].busy,__ATOMIC_SEQ_CST)){ memcpy((uint8_t*)m+C_HEAD+(size_t)m->frame*k,c->b.p+(size_t)c->is.frame*slot,(size_t)c->is.stride*(size_t)c->is.h*3/2); m->f[k].time=(i64_)now(); __atomic_store_n(&m->newest,k,__ATOMIC_RELEASE); } __atomic_add_fetch(&m->f[k].seq,1,__ATOMIC_SEQ_CST); ring(&m->tick); break; } } }
  phone_tell(PH_FRAME,id,&slot,4); }
static void photo(uint32_t id,const std::string&b){ auto c=cam(id); if(!c||b.size()!=sizeof(PhonePhoto))return; PhonePhoto p; memcpy(&p,b.data(),sizeof p); std::lock_guard<std::mutex> g(c->m); if(!c->on||!c->s)return; CShm*m=c->s; m->jpeg_time=(i64_)now(); __atomic_store_n(&m->jpeg_shutter,p.id,__ATOMIC_RELEASE); bool ok=!p.err&&p.len&&p.len<=m->cap&&(size_t)c->is.at+p.len<=c->b.n; if(ok)memcpy((uint8_t*)m+C_HEAD+(size_t)m->frame*C_FRAMES,c->b.p+c->is.at,p.len); if(p.raw){ m->pw=(u32)p.w; m->ph=(u32)p.h; m->pstride=(u32)p.stride; }
  m->jpeg_len=ok?p.len:0; m->jpeg_err=ok?0:1; __atomic_store_n(&m->jpeg_id,p.id,__ATOMIC_RELEASE); ring(&m->tick); }
static bool with_file(int s,const CMsg&a,int fd){ iovec v={(void*)&a,sizeof a}; alignas(8) char b[CMSG_SPACE(4)]={}; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; if(fd>=0){ h.msg_control=b; h.msg_controllen=sizeof b; cmsghdr*k=CMSG_FIRSTHDR(&h); k->cmsg_level=SOL_SOCKET; k->cmsg_type=SCM_RIGHTS; k->cmsg_len=CMSG_LEN(4); memcpy(CMSG_DATA(k),&fd,4); } return sendmsg(s,&h,MSG_NOSIGNAL)==(ssize_t)sizeof a; }
enum { CAMERA_ROOM=C_JPEG+3*3200*1920*3/2/16384*16384 }; // three pictures of the preview and a photo
static int cam_open(Cam&c,const CMsg&q,CMsg&a){ if(!both(CAMERA_ROOM,c.b))return -12; PhoneCamera w{}; w.memory=c.b.id; w.room=c.b.n; w.camera=q.cam; w.w=q.w; w.h=q.h; w.pw=q.what; w.ph=q.turn; w.zoom=q.f[0]; w.at=0; std::string o; struct{ uint32_t id,rest; PhoneCamera c; } x={c.id,0,w}; if(!phone_ask(PH_CAMERA,&x,sizeof x,o,15000)||o.size()!=sizeof w)return -5; memcpy(&w,o.data(),sizeof w); if(w.err)return w.err; if(w.w<=0||w.h<=0||w.stride<w.w||w.slots<1||(size_t)w.frame*(size_t)w.slots>c.b.n||(size_t)w.stride*(size_t)w.h*3/2>w.frame||w.at>c.b.n)return -22;
  const uint32_t fr=((uint32_t)w.stride*(uint32_t)w.h*3/2+4095)&~4095u; c.len=C_HEAD+(size_t)fr*C_FRAMES+C_JPEG; int fd=memfd_create("msh camera",MFD_CLOEXEC); void*p=fd<0||ftruncate(fd,(off_t)c.len)?MAP_FAILED:mmap(nullptr,c.len,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0); if(p==MAP_FAILED){ if(fd>=0)close(fd); return -12; }
  std::lock_guard<std::mutex> g(c.m); CShm*m=(CShm*)p; m->w=(u32)w.w; m->h=(u32)w.h; m->stride=(u32)w.stride; m->frame=fr; m->cap=C_JPEG; m->newest=~0u; c.is=w; c.s=m; a.len=c.len; say("camera %u: pictures of %dx%d, photos of %dx%d",q.cam,w.w,w.h,w.pw,w.ph); return fd<<8; }
void phone_camera(int s){ static std::atomic<uint32_t> ids{1}; std::shared_ptr<Cam> c; for(;;){ CMsg q; if(recv(s,&q,sizeof q,0)!=(ssize_t)sizeof q)break; if(q.op==C_LIST){ std::string o; if(!layers||!phone_ask(PH_CAMERAS,nullptr,0,o,15000)||o.size()%sizeof(CamInfo))o.clear(); if(o.empty())o.assign(1,0); send(s,o.data(),o.size(),MSG_NOSIGNAL); }
    else if(q.op==C_TORCH){ CMsg a{}; a.op=C_TORCH; int32_t e=-5; ask(PH_TORCH,q.f[0],e); a.err=e; send(s,&a,sizeof a,MSG_NOSIGNAL); }
    else if(q.op==C_OPEN&&!c){ c=std::make_shared<Cam>(); c->id=ids++; { std::lock_guard<std::mutex> g(cm); cams[c->id]=c; } CMsg a{}; a.op=C_OPEN; int r=cam_open(*c,q,a); a.err=r<0?r:0; if(r<0)say("the camera does not open: %d",r); with_file(s,a,r<0?-1:r>>8); if(r>=0)close(r>>8); else break; }
    else if(q.op==C_SHOT&&c)phone_tell(PH_CAMERA_SHOT,c->id,&q,sizeof q); else if(q.op==C_SET&&c)phone_tell(PH_CAMERA_SET,c->id,&q,sizeof q); else if(q.op==C_CLOSE)break; }
  if(!c)return; { std::lock_guard<std::mutex> g(cm); cams.erase(c->id); } std::string o; uint32_t id=c->id; bool heard=phone_ask(PH_CAMERA_SHUT,&id,4,o,8000); std::lock_guard<std::mutex> g(c->m); c->on=false; if(c->s)munmap(c->s,c->len); c->s=nullptr; if(c->b.p&&heard)both_done(c->b); }

// ---- the microphone ---- what the driver does not fetch in time is lost, the newest first
struct Ear{ std::mutex m; DRing*r; uint32_t fb; }; static std::mutex em; static std::map<uint32_t,std::shared_ptr<Ear>> ears;
bool phone_hear(uint32_t id,DRing*r,uint32_t rate,uint32_t ch,uint32_t fmt,uint32_t fb){ auto e=std::make_shared<Ear>(); e->r=r; e->fb=fb; { std::lock_guard<std::mutex> g(em); ears[id]=e; } uint32_t q[4]={rate,ch,fmt,id}; int32_t a=-1; if(ask(PH_MIC,q,a,15000)&&!a)return true; phone_deaf(id); return false; }
void phone_deaf(uint32_t id){ std::shared_ptr<Ear> e; { std::lock_guard<std::mutex> g(em); auto i=ears.find(id); if(i==ears.end())return; e=i->second; ears.erase(i); } phone_tell(PH_MIC_SHUT,id,nullptr,0); std::lock_guard<std::mutex> g(e->m); e->r=nullptr; }
static void heard(uint32_t id,const std::string&b){ std::shared_ptr<Ear> e; { std::lock_guard<std::mutex> g(em); auto i=ears.find(id); if(i==ears.end())return; e=i->second; } std::lock_guard<std::mutex> g(e->m); DRing*r=e->r; if(!r)return; uint8_t*d=(uint8_t*)r+4096; uint32_t w=r->wr,room=r->cap-(w-__atomic_load_n(&r->rd,__ATOMIC_ACQUIRE)),k=std::min<uint32_t>((uint32_t)b.size()/e->fb,room); const char*i=b.data(); while(k){ uint32_t at=w%r->cap,c=std::min(k,r->cap-at); memcpy(d+(size_t)at*e->fb,i,(size_t)c*e->fb); i+=(size_t)c*e->fb; w+=c; k-=c; } __atomic_store_n(&r->wr,w,__ATOMIC_RELEASE); ring(&r->tick); }

// ---- films ---- one connection of drivers/video/omx.cc is one decoder of the phone's video chip
enum { VIDEO_IN=8<<20, VIDEO_ROOM=VIDEO_IN+(32<<20) };
struct Maps{ struct M{ uint64_t ino; uint8_t*p; size_t n; }; std::deque<M> l; uint8_t*of(int fd,size_t n){ struct stat s; if(fd<0||fstat(fd,&s))return nullptr; for(auto&m:l)if(m.ino==s.st_ino)return m.n>=n?m.p:nullptr; void*p=mmap(nullptr,n,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0); if(p==MAP_FAILED)return nullptr; if(l.size()>=64){ munmap(l.front().p,l.front().n); l.pop_front(); } l.push_back({s.st_ino,(uint8_t*)p,n}); return (uint8_t*)p; } ~Maps(){ for(auto&m:l)munmap(m.p,m.n); } };
bool phone_video(int s,DMsg&d,int fd){ static std::atomic<uint32_t> ids{1}; Both b{}; int32_t e=-1; const uint32_t id=ids++; void*p=(d.fmt&2)||d.size>VIDEO_IN||fd<0?MAP_FAILED:mmap(nullptr,d.size,PROT_READ,MAP_SHARED,fd,0); if(p!=MAP_FAILED&&both(VIDEO_ROOM,b)){ PhoneVideo v{}; v.memory=b.id; v.room=b.n; v.out=VIDEO_IN; v.video=id; v.codec=d.fmt&1; if(!ask(PH_VIDEO,v,e))e=-1; }
  d.n=e!=0; if(send(s,&d,D_HEAD,MSG_NOSIGNAL)!=(ssize_t)D_HEAD)e=e?e:-2; size_t cap=d.size; Maps maps; while(!e){ VMsg m; iovec io={&m,sizeof m}; alignas(8) char c[CMSG_SPACE(4)]; msghdr h{}; h.msg_iov=&io; h.msg_iovlen=1; h.msg_control=c; h.msg_controllen=sizeof c; ssize_t r; do r=recvmsg(s,&h,MSG_CMSG_CLOEXEC); while(r<0&&errno==EINTR); if(r!=(ssize_t)sizeof m)break; int f=-1; if(cmsghdr*k=CMSG_FIRSTHDR(&h))if(k->cmsg_type==SCM_RIGHTS)memcpy(&f,CMSG_DATA(k),4);
    const uint32_t op=m.op; if(op==V_SHM){ if(p!=MAP_FAILED)munmap(p,cap); cap=m.size; p=cap>VIDEO_IN?MAP_FAILED:mmap(nullptr,cap,PROT_READ,MAP_SHARED,f,0); m.status=p==MAP_FAILED?-1:0; } else if(op==V_CLOSE)m.status=0;
    else { bool ok=true; if(op==V_IN){ ok=p!=MAP_FAILED&&m.size<=cap; if(ok)memcpy(b.p,p,m.size); } const uint64_t size=m.size,uv=m.uv; const uint32_t st=(uint32_t)m.stride; std::string o; struct{ uint32_t id,to; VMsg m; } q={id,op==V_OUT?screen_number(f,size):0,m}; /* the app lays the picture right where HarmonyOS wants it, if it can: it was copied a second time here, by translated code */ ok=ok&&phone_ask(PH_VIDEO_DO,&q,sizeof q,o,8000)&&o.size()==sizeof m; if(ok)memcpy(&m,o.data(),sizeof m); else m.status=-1;
      const bool there=ok&&op==V_OUT&&(m.flags&V_THERE); m.flags&=~V_THERE; if(ok&&op==V_OUT&&m.status==VS_PIC&&!there){ const size_t rows=(size_t)(m.h+1)/2,all=uv+st*rows; uint8_t*t=all<=size&&all<=b.n-VIDEO_IN?maps.of(f,size):nullptr; if(t){ dma_buf_sync y={DMA_BUF_SYNC_START|DMA_BUF_SYNC_WRITE}; ioctl(f,(int)DMA_BUF_IOCTL_SYNC,&y); memcpy(t,b.p+VIDEO_IN,(size_t)st*(size_t)m.h); memcpy(t+uv,b.p+VIDEO_IN+uv,st*rows); y.flags=DMA_BUF_SYNC_END|DMA_BUF_SYNC_WRITE; ioctl(f,(int)DMA_BUF_IOCTL_SYNC,&y); } else m.status=-1; } }
    if(f>=0)close(f); if(send(s,&m,sizeof m,MSG_NOSIGNAL)!=(ssize_t)sizeof m||op==V_CLOSE)break; }
  if(p!=MAP_FAILED)munmap(p,cap); std::string o; if(b.p){ uint32_t x=id; if(phone_ask(PH_VIDEO_SHUT,&x,4,o,8000))both_done(b); } return e==0; }

// ---- files ---- paths are HarmonyOS'; ".." does not lead out
static std::string inside(const std::string&p){ if(p.empty()||p[0]!='/'||(p+"/").find("/../")!=p.npos)return ""; return ROOT+p; }
struct Coming{ int f=-1; std::string path,bad; }; static std::map<uint32_t,Coming> coming;
static void file(uint32_t id,const std::string&p){ Coming c; c.path=inside(p); if(c.path.empty())c.bad="a bad path"; else { std::string d=c.path.substr(0,c.path.rfind('/')); if(!is_dir(d))mkdirs(d,0771); c.f=open((c.path+".part").c_str(),O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC,0666); if(c.f<0)c.bad=strerror(errno); else { fchmod(c.f,0666); struct stat q; if(!stat(d.c_str(),&q))(void)!fchown(c.f,q.st_uid,q.st_gid); } } /* as what lies there already */ coming[id]=c; }
static void part(uint32_t id,const std::string&b){ auto i=coming.find(id); if(i==coming.end()||i->second.f<0||!i->second.bad.empty())return; size_t k=0; while(k<b.size()){ ssize_t n=write(i->second.f,b.data()+k,b.size()-k); if(n<=0){ i->second.bad=strerror(errno); return; } k+=(size_t)n; } }
static void whole(uint32_t id){ auto i=coming.find(id); if(i==coming.end())return; Coming c=i->second; coming.erase(i); if(c.f>=0)close(c.f); std::string t=c.path+".part"; if(c.bad.empty()&&rename(t.c_str(),c.path.c_str()))c.bad=strerror(errno); if(!c.bad.empty()&&c.f>=0)unlink(t.c_str()); phone_tell(PH_ANSWER,id,c.bad.data(),c.bad.size()); }
static void fetch(uint32_t id,std::string p){ p=inside(p); int f=p.empty()?-1:open(p.c_str(),O_RDONLY|O_CLOEXEC); std::vector<char> b(256<<10); ssize_t n; while(f>=0&&(n=read(f,b.data(),b.size()))>0)if(!phone_tell(PH_FETCHED,id,b.data(),(size_t)n))break; if(f>=0)close(f); phone_tell(PH_FETCHED,id,nullptr,0); }

static bool get(void*p,size_t n){ size_t k=0; while(k<n){ ssize_t r=read(line,(char*)p+k,n-k); if(r>0)k+=(size_t)r; else if(r<0&&errno==EINTR)continue; else usleep(100000); } return true; } // nothing to read: the app is not there yet
static void listens(){ PhoneHead h; std::string b; for(;;){ get(&h,sizeof h); while(h.magic!=PH_MAGIC||h.n>PH_MOST){ memmove(&h,(char*)&h+1,sizeof h-1); get((char*)&h+sizeof h-1,1); } b.resize(h.n); if(h.n)get(&b[0],h.n); switch(h.kind){ case PH_ANSWER:{ std::lock_guard<std::mutex> g(am); auto i=asks.find(h.id); if(i!=asks.end()){ i->second->there=true; i->second->s.swap(b); ac.notify_all(); } break; }
    case PH_SENSED:sensed(b); break; case PH_FRAME:frame(h.id,b); break; case PH_PHOTO:photo(h.id,b); break; case PH_HEARD:heard(h.id,b); break; case PH_FILE:file(h.id,b); break; case PH_FILE_PART:part(h.id,b); break; case PH_FILE_END:whole(h.id); break; case PH_FETCH:std::thread(fetch,h.id,b).detach(); break; default:break; } } }
void phone_open(int f){ if(f<0){ say("no line for the phone's parts"); return; } line=f; std::thread(listens).detach(); }

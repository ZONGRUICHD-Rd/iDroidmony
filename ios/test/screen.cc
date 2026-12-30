// screen.cc: tries ios/guest/screen.cc inside the virtual machine, as its first program: pictures of every format, see-through, cut out and stretched, go to the screen as HarmonyOS' display driver sends them. With drmy.layers the engine
// gets lists of them, without it the dots; both have to look the same (ios/test/screen.py). Then as many frames as go in five seconds.
//   clang++ ... ios/test/screen.cc ios/guest/screen.cc -o init (as ios/guest/host.sh does), in an initrd of its own, with ios/engine/linux/main.c and DUMP=12
#include "../guest/host.h"
#include "../../protocol/disp.h"
#include <linux/reboot.h>
#include <poll.h>
#include <stdarg.h>
#include <stddef.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
std::atomic<int> slow{1};
void say(const char*f,...){ char b[900]; va_list a; va_start(a,f); int n=vsnprintf(b,sizeof b-1,f,a); va_end(a); b[n++]='\n'; int k=open("/dev/kmsg",O_WRONLY|O_CLOEXEC); (void)!write(k,b,(size_t)n); close(k); }
#include "../guest/phone.h"
void phone_vibrator(int){} void phone_sensors(int){} void phone_camera(int){} bool phone_video(int,DMsg&,int){ return false; } void phone_light(uint32_t){} bool phone_hear(uint32_t,DRing*,uint32_t,uint32_t,uint32_t,uint32_t){ return false; } void phone_deaf(uint32_t){}
void app_event(const char*,...){} void app_sound(const void*,size_t){}
static double now(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return (double)t.tv_sec+(double)t.tv_nsec/1e9; }
static int word(const char*k,int or_){ char b[4096]={}; int f=open("/proc/cmdline",O_RDONLY); (void)!read(f,b,4095); close(f); const char*p=strstr(b,k); return p?atoi(p+strlen(k)):or_; }
static int join(){ int s=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC,0); sockaddr_un a{}; a.sun_family=AF_UNIX; a.sun_path[1]='m'; memset(a.sun_path+2,'0',8); size_t k=strlen(MSHDISP); memcpy(a.sun_path+10,MSHDISP,k); if(connect(s,(sockaddr*)&a,(socklen_t)(offsetof(sockaddr_un,sun_path)+10+k)))say("test: connect: %s",strerror(errno)); return s; }
static int hear(int s,DMsg&m){ iovec v={&m,sizeof m}; alignas(8) char c[CMSG_SPACE(16)]; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; h.msg_control=c; h.msg_controllen=sizeof c; if(recvmsg(s,&h,0)<(ssize_t)D_HEAD)return -2; int f=-1; if(cmsghdr*q=CMSG_FIRSTHDR(&h))memcpy(&f,CMSG_DATA(q),4); return f; }
struct B{ uint64_t ino; uint8_t*p; int w,h; uint32_t f,row; };
static B make(int s,int w,int h,uint32_t f){ DMsg m; memset(&m,0,sizeof m); m.type=D_ALLOC; m.w=w; m.h=h; m.fmt=f; m.stride=d_row((uint32_t)w*d_bpp(f),d_bpp(f)); m.size=(u64)m.stride*(u64)h; send(s,&m,D_HEAD,0); uint32_t row=m.stride; size_t n=m.size+D_META; int fd=hear(s,m); void*p=mmap(nullptr,n,PROT_READ|PROT_WRITE,MAP_SHARED,fd,0); if(p==MAP_FAILED)say("test: mmap: %s",strerror(errno)); close(fd);
  B b={m.seq,(uint8_t*)p,w,h,f,row}; for(int y=0;y<h;y++)for(int x=0;x<w;x++){ uint32_t r=(uint32_t)(x*255/w),g=(uint32_t)(y*255/h),bl=(uint32_t)((x/16^y/16)&1?200:40),a=(uint32_t)(255*(h-y)/h); uint8_t*o=b.p+(size_t)y*row; switch(f){ case 3:{ uint16_t v=(uint16_t)(r>>3<<11|g>>2<<5|bl>>3); memcpy(o+2*x,&v,2); break; } case 34:{ uint32_t v=r<<2|g<<12|bl<<22|3u<<30; memcpy(o+4*x,&v,4); break; } case 39:{ _Float16 v[4]={(_Float16)((float)r/255),(_Float16)((float)g/255),(_Float16)((float)bl/255),1}; memcpy(o+8*x,v,8); break; } case 12:{ uint32_t v=r*a/255|(g*a/255)<<8|(bl*a/255)<<16|a<<24; memcpy(o+4*x,&v,4); break; } default:{ uint32_t v=r|g<<8|bl<<16; memcpy(o+4*x,&v,4); } } } return b; }
static DLayer at(const B&b,int x,int y,int w,int h,float al=1,uint32_t fl=0){ DLayer d; memset(&d,0,sizeof d); d.ino=b.ino; d.dst[0]=x; d.dst[1]=y; d.dst[2]=w; d.dst[3]=h; d.crop[2]=b.w; d.crop[3]=b.h; d.alpha=al; d.fmt=b.f; d.flags=fl|(b.f==11||b.f==3?2:0); d.fence=-1; return d; }
static DLayer plain(uint32_t c,int x,int y,int w,int h,float al=1){ DLayer d; memset(&d,0,sizeof d); d.dst[0]=x; d.dst[1]=y; d.dst[2]=w; d.dst[3]=h; d.crop[2]=w; d.crop[3]=h; d.alpha=al; d.flags=1; d.color=c; d.fence=-1; return d; }
static uint64_t seq; static bool show(int s,std::vector<DLayer> l,bool wait=true){ DMsg m; memset(&m,0,D_HEAD); m.type=D_SHOW; m.seq=++seq; m.n=(u32)l.size(); memcpy(m.l,l.data(),l.size()*sizeof(DLayer)); if(send(s,&m,D_HEAD+l.size()*sizeof(DLayer),0)<0)return false; if(!wait)return true; for(;;){ pollfd p={s,POLLIN,0}; if(poll(&p,1,4000)<=0){ say("test: frame %llu is not answered",(unsigned long long)seq); return false; } hear(s,m); if(m.type==D_DONE&&m.seq==seq)return true; } }
int main(){ mkdir("/proc",0755); mount("p","/proc","proc",0,nullptr); mount("s","/sys","sysfs",0,nullptr); mount("d","/dev","devtmpfs",0,nullptr); layers=word("drmy.layers=",0)==1; const int W=word("drmy.w=",480),H=word("drmy.h=",1040); if(!screen_open(W,H,word("drmy.hz=",60),320)||!screen_listen(0))say("test: no screen");
  int s=join(); DMsg m; memset(&m,0,sizeof m); m.type=D_DISPLAY; send(s,&m,D_HEAD,0); hear(s,m); say("test: %dx%d, lists %d",m.w,m.h,(int)layers);
  int al=join(); B full=make(al,W,H,12),x=make(al,W,H,11),r5=make(al,200,300,3),ten=make(al,160,160,34),half=make(al,160,160,39),bar=make(al,W,96,12); bool ok=true; auto go=[&](std::vector<DLayer> l){ ok&=show(s,l); };
  go({at(full,0,0,W,H)}); go({at(x,0,0,W,H),at(bar,0,0,W,96),at(bar,0,H-96,W,96,.5f)}); go({at(r5,40,100,200,300),at(ten,260,100,160,160),at(half,260,300,160,160)});
  { DLayer c=at(full,20,200,300,500); c.crop[0]=50; c.crop[1]=60; c.crop[2]=300; c.crop[3]=500; go({plain(0xff804020,0,0,W,H),c,plain(0x80ff0000,100,300,200,200),plain(0xff00ff00,150,350,50,50,.25f)}); }
  go({at(x,-60,-80,W,H),at(bar,100,900,W,96)}); go({at(x,0,0,W,H),at(ten,0,0,320,320),at(half,0,400,320,320,.7f),at(r5,10,740,150,100,1,4),at(r5,170,740,100,150,1,8),at(r5,280,740,150,100,.8f,12)}); go({plain(0xff0000ff,0,0,W,H),at(bar,0,500,W,96,1,2)}); { std::vector<DLayer> l={at(x,0,0,W,H)}; for(int i=0;i<11;i++)l.push_back(at(bar,i*8,i*90,W-i*16,96,1-(float)i*.05f)); go(l); } 
  { DMsg f; memset(&f,0,D_HEAD); f.type=D_FREE; f.seq=ten.ino; send(al,&f,D_HEAD,0); munmap(ten.p,(size_t)ten.row*160+D_META); } go({at(full,0,0,W,H)}); ok&=show(s,{at(ten,0,0,160,160)}); /* one that is gone */ go({at(full,0,0,W,H)});
  double t=now(),e=t+5; int n=0; while(ok&&now()<e){ ok&=show(s,{at(n&1?x:full,0,0,W,H),at(bar,0,0,W,96),at(bar,0,H-96,W,96,.5f)}); n++; } t=now()-t; say("test: %s, %d frames in %.2f s: %.2f ms each",ok?"good":"BAD",n,t,t*1000/n);
  double c=now(); int beats=0; uint64_t beat0=0; double last=0,worst=0; std::vector<double> v; while(now()<c+3){ pollfd p={s,POLLIN,0}; if(poll(&p,1,500)<=0)break; hear(s,m); if(m.type!=D_VSYNC)continue; beat0=m.seq; double k=now(); if(last)v.push_back((k-(double)m.seq/1e9)*1000); last=k; beats++; } for(double d:v)worst=std::max(worst,d); double sum=0; for(double d:v)sum+=d; { DMsg q; memset(&q,0,D_HEAD); q.type=D_VSYNC; q.n=0; send(s,&q,D_HEAD,0); usleep(100000); pollfd p={s,POLLIN,0}; while(poll(&p,1,0)>0)hear(s,m); int off=0,on=0; for(double e=now()+1;now()<e;)if(poll(&p,1,100)>0){ hear(s,m); off+=m.type==D_VSYNC; } q.n=1; send(s,&q,D_HEAD,0); double w=0; for(double e=now()+1;now()<e;)if(poll(&p,1,100)>0){ hear(s,m); if(m.type!=D_VSYNC)continue; on++; double k=((double)m.seq-(double)beat0)/1e9*word("drmy.hz=",60); k-=(double)(long)(k+.5); w=std::max(w,k<0?-k:k); } say("test: %d beats while none were wanted, %d in the second after, at most %.3f of a beat out of step",off,on,w); }
  say("test: %d beats in 3 s, late by %.2f ms, at worst %.2f ms",beats,sum/(double)v.size(),worst); close(s); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

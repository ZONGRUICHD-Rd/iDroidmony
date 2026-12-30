// phone.cc: tries ios/guest/phone.cc inside the virtual machine, as its first program: plays HarmonyOS' drivers (drivers/camera, sensor, vibrator, audio, video), while ios/engine/linux/phone.h plays the app (PHONE=1, LAYERS=1). Files go in and out on the way.
//   clang++ ... ios/test/phone.cc ios/guest/screen.cc ios/guest/phone.cc -o init (as ios/guest/host.sh does)
#include "../guest/host.h"
#include "../guest/phone.h"
#include "../../protocol/cam.h"
#include "../../protocol/sen.h"
#include "../../protocol/vib.h"
#include <linux/reboot.h>
#include <poll.h>
#include <stdarg.h>
#include <stddef.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
std::atomic<int> slow{1}; static int wrong;
void say(const char*f,...){ char b[900]; va_list a; va_start(a,f); int n=vsnprintf(b,sizeof b-1,f,a); va_end(a); b[n++]='\n'; int k=open("/dev/kmsg",O_WRONLY|O_CLOEXEC); (void)!write(k,b,(size_t)n); close(k); }
void app_event(const char*,...){} void app_sound(const void*,size_t){}
bool is_dir(const std::string&p){ struct stat s; return !stat(p.c_str(),&s)&&S_ISDIR(s.st_mode); } void mkdirs(const std::string&p,unsigned m){ for(size_t i=1;i<=p.size();i++)if(i==p.size()||p[i]=='/')mkdir(p.substr(0,i).c_str(),(mode_t)m); }
std::vector<std::string> list_dir(const std::string&){ return {}; }
static void check(const char*what,bool ok){ say("test: %s: %s",what,ok?"good":"BAD"); wrong+=!ok; }
static int join(){ int s=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC,0); sockaddr_un a{}; a.sun_family=AF_UNIX; a.sun_path[1]='m'; memset(a.sun_path+2,'0',8); size_t k=strlen(MSHDISP); memcpy(a.sun_path+10,MSHDISP,k); if(connect(s,(sockaddr*)&a,(socklen_t)(offsetof(sockaddr_un,sun_path)+10+k)))say("test: connect: %s",strerror(errno)); timeval t{10,0}; setsockopt(s,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof t); return s; }
static int as(uint32_t type,uint32_t n=0){ int s=join(); DMsg m; memset(&m,0,sizeof m); m.type=type; m.n=n; send(s,&m,D_HEAD,0); return s; }
static ssize_t with(int s,void*p,size_t n,int*f){ iovec v={p,n}; alignas(8) char c[CMSG_SPACE(16)]; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; h.msg_control=c; h.msg_controllen=sizeof c; ssize_t r=recvmsg(s,&h,0); *f=-1; if(cmsghdr*q=r<0?nullptr:CMSG_FIRSTHDR(&h))memcpy(f,CMSG_DATA(q),4); return r; }
static bool pass(int s,const void*p,size_t n,int f){ iovec v={(void*)p,n}; alignas(8) char c[CMSG_SPACE(4)]={}; msghdr h{}; h.msg_iov=&v; h.msg_iovlen=1; if(f>=0){ h.msg_control=c; h.msg_controllen=sizeof c; cmsghdr*k=CMSG_FIRSTHDR(&h); k->cmsg_level=SOL_SOCKET; k->cmsg_type=SCM_RIGHTS; k->cmsg_len=CMSG_LEN(4); memcpy(CMSG_DATA(k),&f,4); } return sendmsg(s,&h,0)>=0; }
static int port(const char*name){ for(int i=0;i<200;i++){ for(int k=1;k<5;k++){ for(int d=0;d<9;d++){ char p[80],b[80]={}; snprintf(p,80,"/sys/class/virtio-ports/vport%dp%d/name",d,k); int f=open(p,O_RDONLY); if(f<0)continue; (void)!read(f,b,79); close(f); if(!strncmp(b,name,strlen(name))){ snprintf(p,80,"/dev/vport%dp%d",d,k); return open(p,O_RDWR|O_CLOEXEC); } } } usleep(50000); } return -1; }
static void camera(){ int s=as(D_CAMERA); CMsg q{}; q.op=C_LIST; send(s,&q,sizeof q,0); CamInfo l[4]; ssize_t n=recv(s,l,sizeof l,0); check("cameras",n==(ssize_t)sizeof(CamInfo)&&l[0].turn==90&&l[0].nsize==1&&l[0].size[0][0]==640&&l[0].nshot==1&&l[0].shot[0][1]==480); q.op=C_TORCH; q.f[0]=.5f; send(s,&q,sizeof q,0); CMsg a{}; recv(s,&a,sizeof a,0); check("torch",a.op==C_TORCH&&!a.err);
  q=CMsg{}; q.op=C_OPEN; q.w=640; q.h=480; q.what=640; q.turn=480; q.f[0]=1; send(s,&q,sizeof q,0); int f; with(s,&a,sizeof a,&f); check("camera opens",!a.err&&f>=0&&a.len>C_JPEG); if(f<0)return; CShm*m=(CShm*)mmap(nullptr,a.len,PROT_READ|PROT_WRITE,MAP_SHARED,f,0); close(f); int seen=0,last=-1,torn=0; for(int i=0;i<150&&seen<30;i++){ usleep(10000); uint32_t k=__atomic_load_n(&m->newest,__ATOMIC_ACQUIRE); if(k>=C_FRAMES)continue; __atomic_add_fetch(&m->f[k].busy,1,__ATOMIC_SEQ_CST); uint8_t*p=(uint8_t*)m+C_HEAD+(size_t)m->frame*k; int v=p[0]; if(!(m->f[k].seq&1)){ if(p[m->stride*m->h*3/2-1]!=v||p[m->stride*100+77]!=v)torn++; if(v!=last)seen++; last=v; } __atomic_sub_fetch(&m->f[k].busy,1,__ATOMIC_SEQ_CST); }
  say("test: %d pictures of %ux%u, %d torn",seen,m->w,m->h,torn); check("camera pictures",seen>=30&&!torn&&m->stride==704); q=CMsg{}; q.op=C_SHOT; q.id=7; send(s,&q,sizeof q,0); for(int i=0;i<300&&__atomic_load_n(&m->jpeg_id,__ATOMIC_ACQUIRE)!=7;i++)usleep(10000); uint8_t*j=(uint8_t*)m+C_HEAD+(size_t)m->frame*C_FRAMES; check("photo",m->jpeg_id==7&&m->jpeg_len==100000&&!m->jpeg_err&&j[0]==0x5a&&j[99999]==0x5a); close(s); usleep(300000); }
static void film(){ int s=join(); const size_t cap=1<<20; int f=memfd_create("film",0); (void)!ftruncate(f,cap); uint8_t*p=(uint8_t*)mmap(nullptr,cap,PROT_READ|PROT_WRITE,MAP_SHARED,f,0); DMsg d; memset(&d,0,sizeof d); d.type=D_VIDEO; d.size=cap; pass(s,&d,D_HEAD,f); recv(s,&d,sizeof d,0); check("film opens",!d.n); uint32_t sum=0; for(int i=0;i<50000;i++){ p[i]=(uint8_t)(i*13); sum=sum*31+p[i]; } VMsg m; memset(&m,0,sizeof m); m.op=V_IN; m.size=50000; send(s,&m,sizeof m,0); recv(s,&m,sizeof m,0); check("film goes in",!m.status);
  int o=memfd_create("out",0); (void)!ftruncate(o,1<<20); memset(&m,0,sizeof m); m.op=V_OUT; m.size=1<<20; m.stride=256; m.uv=256*128; pass(s,&m,sizeof m,o); int r=(int)recv(s,&m,sizeof m,0); uint8_t*q=(uint8_t*)mmap(nullptr,1<<20,PROT_READ,MAP_SHARED,o,0); uint32_t v; memcpy(&v,q,4); say("test: status %d, %dx%d, row %d, %x for %x, %d %d %d",m.status,m.w,m.h,m.stride,v,sum,q[4],q[256*128*3/2-1],q[256*128*3/2]); check("film comes out",r==(int)sizeof m&&m.status==VS_PIC&&m.w==256&&v==sum&&q[4]==77&&q[256*128*3/2-1]==77&&!q[256*128*3/2]); close(s); }
int main(){ mkdir("/proc",0755); mount("p","/proc","proc",0,nullptr); mount("s","/sys","sysfs",0,nullptr); mount("d","/dev","devtmpfs",0,nullptr); layers=true; if(!screen_open(480,1040,60,320)||!screen_listen(0))say("test: no screen"); int p=port("moe.n4tsu.droidmony.dev"); say("test: the line: %d",p); phone_open(p);
  std::string o; check("whom to trust",phone_ask(PH_LAND,nullptr,0,o,8000)&&o.empty()); { int s=as(D_SENSOR); SenCmd q{SEN_LIST,0,0,0}; send(s,&q,sizeof q,0); SenInfo i[4]; ssize_t n=recv(s,i,sizeof i,0); check("sensors",n==(ssize_t)sizeof(SenInfo)&&i[0].type==1&&i[0].min_us==10000); q.op=SEN_ENABLE; q.type=1; send(s,&q,sizeof q,0); SenEv e{}; n=recv(s,&e,sizeof e,0); check("sensor",n==(ssize_t)sizeof e&&e.count==3&&e.v[1]==2&&e.timestamp>0); close(s); }
  { int s=as(D_VIBRATOR); VibMsg q{}; q.op=VIB_ONCE; q.duration=40; send(s,&q,sizeof q,0); usleep(100000); close(s); close(as(D_LIGHT,99)); }
  camera(); { int s=join(); DMsg m; memset(&m,0,sizeof m); m.type=D_MIC; m.w=48000; m.h=1; m.fmt=1; m.stride=2; m.n=480; send(s,&m,D_HEAD,0); int f; with(s,&m,sizeof m,&f); check("microphone",f>=0&&m.size); if(f>=0){ DRing*r=(DRing*)mmap(nullptr,m.size,PROT_READ|PROT_WRITE,MAP_SHARED,f,0); int16_t*d=(int16_t*)((uint8_t*)r+4096),next=0; int n=0; bool ok=true; for(int i=0;i<200&&n<20000;i++){ usleep(10000); while(r->rd!=__atomic_load_n(&r->wr,__ATOMIC_ACQUIRE)){ ok&=d[r->rd%r->cap]==next; next++; n++; __atomic_add_fetch(&r->rd,1,__ATOMIC_RELEASE); } } say("test: %d samples",n); check("samples",ok&&n>=20000); } close(s); }
  film(); usleep(500000); say("test: %s",wrong?"BAD":"all good"); usleep(300000); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

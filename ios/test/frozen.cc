// frozen.cc: an app whose main thread waits for an answer that never comes (ios/guest/frozen.h), with the runtime's messages between two programs. The first program of a virtual machine; the runtime at /g/msh, this one also as /t
#include "frozen.h"
#include <dirent.h>
#include <signal.h>
#include <stdarg.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <thread>
#include <atomic>
#include <mutex>
#include <condition_variable>
void say(const char*f,...){ va_list a; va_start(a,f); printf("test: "); vprintf(f,a); printf("\n"); fflush(stdout); va_end(a); }
std::string read_file(const std::string&p){ std::string s; int f=open(p.c_str(),O_RDONLY|O_CLOEXEC); if(f<0)return s; char b[65536]; ssize_t n; while((n=read(f,b,sizeof b))>0)s.append(b,(size_t)n); close(f); return s; }
std::vector<std::string> list_dir(const std::string&p){ std::vector<std::string> v; if(DIR*d=opendir(p.c_str())){ while(dirent*e=readdir(d))if(e->d_name[0]!='.')v.push_back(e->d_name); closedir(d); } return v; }
const char*runtime(){ return "/g/msh"; }
struct Bwr{ uint64_t wsize,wdone,wbuf,rsize,rdone,rbuf; }; struct __attribute__((packed)) Td{ uint64_t target,cookie; uint32_t code,flags,pid,euid; uint64_t dsize,osize,data,offs; };
static const uint32_t TRANSACTION=0x40406300,BC_FREE_=0x40086303,ENTER=0x630c,REPLY=0x40406301,R_TRANSACTION=0x80407202,R_REPLY=0x80407203,R_FAILED=0x7211,R_DEAD=0x7205; static const unsigned long WRITE_READ=0xc0306201,CONTEXT_MGR=0x40046207;
static int binder(){ int f=open("/dev/binder",O_RDWR|O_CLOEXEC); if(f<0||mmap(nullptr,1<<20,PROT_READ,MAP_PRIVATE,f,0)==MAP_FAILED){ printf("app: no binder: %s\n",strerror(errno)); _exit(3); } return f; }
/** Reads until one of the kinds of news that matter here; the program of a phone does the same. */
static uint32_t news(int f,Td&d){ static thread_local uint32_t r[64]; static thread_local uint64_t have=0,at=0; for(;;){ while(at<have){ uint32_t c=r[at/4]; at+=4; uint32_t n=c>>16&0x3fff; if(c==R_TRANSACTION||c==R_REPLY)memcpy(&d,(char*)r+at,64); at+=n; if(c==R_TRANSACTION||c==R_REPLY||c==R_FAILED||c==R_DEAD)return c; } Bwr b{0,0,0,sizeof r,0,(uint64_t)r}; if(ioctl(f,WRITE_READ,&b)<0&&errno!=EINTR){ printf("app: read: %s\n",strerror(errno)); _exit(4); } have=b.rdone; at=0; } }
static void send(int f,uint32_t what,uint32_t code,const void*p,size_t n){ struct __attribute__((packed)){ uint32_t c; Td d; } w{what,{}}; w.d.code=code; w.d.data=(uint64_t)p; w.d.dsize=n; Bwr b{sizeof w,0,(uint64_t)&w,0,0,0}; ioctl(f,WRITE_READ,&b); }
extern "C" __attribute__((noinline)) void waits_for_good(){ std::mutex m; std::unique_lock<std::mutex> l(m); std::condition_variable c; while(true)c.wait(l); }
extern "C" __attribute__((noinline)) int asks_the_service(int f,int code){ static const char16_t name[]=u"ohos.test.IFolderColour"; struct{ int32_t a,b; char16_t s[24]; } p{0,24,{}}; memcpy(p.s,name,sizeof name); send(f,TRANSACTION,(uint32_t)code,&p,sizeof p); Td d; uint32_t r=news(f,d); return r==R_REPLY?0:r==R_FAILED?-1:-2; }
static int service(){ int f=binder(),z=0; if(ioctl(f,CONTEXT_MGR,&z)){ printf("service: %s\n",strerror(errno)); return 5; } const auto serve=[f]{ uint32_t e=ENTER; Bwr b{4,0,(uint64_t)&e,0,0,0}; ioctl(f,WRITE_READ,&b); for(;;){ Td d; if(news(f,d)!=R_TRANSACTION)continue; if(d.code==7)waits_for_good(); send(f,REPLY,0,"yes.",4); } }; for(int i=0;i<3;i++)std::thread(serve).detach(); serve(); return 0; }
static int client(){ int f=binder(); printf("app: call 1: %d\n",asks_the_service(f,1)); double t=time(nullptr); int r=asks_the_service(f,7); printf("app: call 7: %d after %.0f s\n",r,time(nullptr)-t); printf("app: call 2: %d\n",asks_the_service(f,2)); std::thread([f]{ uint32_t e=ENTER; Bwr b{4,0,(uint64_t)&e,0,0,0}; ioctl(f,WRITE_READ,&b); Td d; for(;;)news(f,d); }).detach(); /* one that only waits for work */ t=time(nullptr); std::thread([&]{ r=asks_the_service(f,7); }).join(); /* another thread asks, this one waits for it */ printf("app: call 7 by another: %d after %.0f s\n",r,time(nullptr)-t); printf("app: call 3: %d\n",asks_the_service(f,3)); fflush(stdout); return 0; }
int main(int n,char**a){ setvbuf(stdout,nullptr,_IOLBF,0); if(n>1&&!strcmp(a[1],"service"))return service(); if(n>1&&!strcmp(a[1],"client"))return client(); if(n>2&&!strcmp(a[1],"--frozen"))return frozen_main(atoi(a[2]));
  mount("p","/proc","proc",0,0); mount("s","/sys","sysfs",0,0); mount("d","/dev","devtmpfs",0,0); int c=open("/dev/console",O_RDWR); dup2(c,0); dup2(c,1); dup2(c,2); mkdir("/tmp",0777); mount("t","/tmp","tmpfs",0,0); system("true"); { std::string p; for(const char*q=ROOT "/x";*q;q++){ if(*q=='/'&&!p.empty())mkdir(p.c_str(),0755); p+=*q; } } mkdir(RUN,0755); { std::string s=read_file("/t"); int f=open(ROOT "/t",O_WRONLY|O_CREAT,0755); (void)!write(f,s.data(),s.size()); close(f); } mkdir(ROOT "/dev",0755); mkdir(ROOT "/proc",0755); mount("p",ROOT "/proc","proc",0,0);
  auto go=[](std::vector<const char*> v){ pid_t p=fork(); if(!p){ setsid(); v.push_back(nullptr); execv(v[0],(char**)v.data()); _exit(127); } return p; }; go({"/g/msh","-d",ROOT}); sleep(1); pid_t s=go({"/g/msh","1" ROOT,"/t","t","service"}); sleep(1); pid_t p=go({"/g/msh",ROOT,"/t","t","client"}); int told=0,given=0,st=0; bool ended=false; double t0=time(nullptr);
  while(time(nullptr)-t0<50&&!ended){ sleep(2); frozen_look({p},[&](int q,long k){ told++; say("%s %d stands still, its main thread in call %ld",name_of(q).c_str(),q,k); std::string o=run_out({"/proc/1/exe","--frozen",std::to_string(q)}); fputs(o.c_str(),stdout); },[&](int q,uint64_t at){ char h[24]; snprintf(h,24,"%llx",(unsigned long long)at); std::string o=run_out({"/g/msh","-g",ROOT,h}); given+=o.find("given up")!=o.npos; say("%d gets no answer: %s",q,o.c_str()); }); ended=waitpid(p,&st,WNOHANG)==p; }
  say("%s: told %d, given up %d, the app ended %d with %x, the service lives %d",told==2&&given==2&&ended&&!st&&!kill(s,0)?"good":"BAD",told,given,ended,st,!kill(s,0)); fputs(read_file(RUN "/rt.log").c_str(),stdout); fflush(stdout); sleep(1); reboot(RB_POWER_OFF); for(;;)pause(); }

// The first program of the virtual machine (pid 1), a static one. HarmonyOS runs in here as it does on an Android phone: as programs of Droidmony's runtime (runtime/), on a Linux kernel. What Android and
// Droidmony's app do on the phone is done by this program: it mounts the firmware (prepare.cc), takes the pictures and the sound (screen.cc), starts HarmonyOS, and passes on what the app on iOS says.
//   disks, by the serial number the app gives them: guest (Droidmony's own files, image.sh), system, chip_prod, sys_prod, vendor, cust (the firmware's images), data (all that is written)
//   ports: moe.n4tsu.droidmony.ctl (lines, see order()), moe.n4tsu.droidmony.snd (parts of sound: "PCM", stream, rate, channels | format<<8, bytes; then the samples)
#include "image.h"
#include "pace.h"
#include "host.h"
#include "phone.h"
#include "groups.h"
#include "frozen.h"
#include "chip.h"
#include "first.h"
#include <arpa/inet.h>
#include <dirent.h>
#include <linux/input-event-codes.h>
#include <linux/reboot.h>
#include <net/if.h>
#include <net/route.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <sys/personality.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/swap.h>
#include <sys/syscall.h>
#include <sys/sysinfo.h>
#include <sys/wait.h>
#include <time.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <mutex>
#include <thread>
int input[4]={-1,-1,-1,-1}; static Conf conf; static std::atomic<int> ctl{-1},snd{-1}; static std::mutex wm; static std::atomic<bool> stopping,halt;
static uint64_t ms(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return (uint64_t)t.tv_sec*1000+(uint64_t)t.tv_nsec/1000000; }
void say(const char*f,...){ char b[1200]; va_list a; va_start(a,f); int n=vsnprintf(b,sizeof b-1,f,a); va_end(a); if(n>(int)sizeof b-2)n=sizeof b-2; b[n++]='\n'; int k=open("/dev/kmsg",O_WRONLY|O_CLOEXEC); if(k>=0){ (void)!write(k,b,(size_t)n); close(k); } else (void)!write(2,b,(size_t)n); }
static void line(const std::string&s){ std::lock_guard<std::mutex> g(wm); int f=ctl; size_t k=0; while(f>=0&&k<s.size()){ pollfd q={f,POLLOUT,0}; if(poll(&q,1,2000)<=0||!(q.revents&POLLOUT))return; ssize_t n=write(f,s.data()+k,s.size()-k); if(n<=0)return; k+=(size_t)n; } }
void app_event(const char*f,...){ char b[1200]; va_list a; va_start(a,f); int n=vsnprintf(b,sizeof b-1,f,a); va_end(a); if(n>(int)sizeof b-2)n=sizeof b-2; b[n++]='\n'; line(std::string(b,(size_t)n)); }
void app_sound(const void*p,size_t n){ static std::mutex m; std::lock_guard<std::mutex> g(m); int f=snd; if(f<0)return; pollfd q={f,POLLOUT,0}; if(poll(&q,1,0)<=0||!(q.revents&POLLOUT))return; /* nobody takes it: rather a gap than a delay */ size_t k=0; while(k<n){ ssize_t w=write(f,(const char*)p+k,n-k); if(w<=0)return; k+=(size_t)w; } }

// ---- time ---- which can run slower than the clock on the wall (slow.c): HarmonyOS kills what does not answer in time, and here everything takes longer than on a phone
std::atomic<int> slow{1}; static std::mutex tm; static uint64_t since; static long long told; // the counter and the time of day when the app told it
static uint64_t counter(){ uint64_t v; asm volatile("isb; mrs %0, cntvct_el0":"=r"(v)); return v; }
static uint64_t counts(){ uint64_t v; asm volatile("mrs %0, cntfrq_el0":"=r"(v)); return v; }
static void slower(int k){ char b[8]; snprintf(b,8,"%d",k); int f=open("/sys/module/slow/parameters/times",O_WRONLY|O_CLOEXEC); if(f>=0&&write(f,b,strlen(b))>0){ slow=k; say("time runs at 1/%d",k); } else say("time stays as it is: %s",strerror(errno)); if(f>=0)close(f); }
/** What has to be done again and again, timed by the machine's counter: 4 on a machine that needs about 60 ms, more on a slower one. An iPhone 18 Pro needs 32 to 38 ms, and HarmonyOS starts on it in real time;
 *  only not known for the first start, which installs the apps: that one stays slow, and so does the next try if one in real time fails or takes longer than two minutes. */
static std::atomic<bool> brisk{false}; static bool quick; // quick: Droidmony's own engine runs here, not QEMU
static int pace(){ static uint32_t m[4096]; uint64_t t=counter(); uint32_t x=1; for(int i=0;i<6000000;i++){ x=x*1664525+1013904223; uint32_t&c=m[x>>20]; c+=x; if(c&64)x^=c>>3; else x+=(uint32_t)i; } asm volatile(""::"r"(x)); uint64_t n=(counter()-t)*1000/counts(); int k=(int)((n*4+60/2)/60); say("a measured piece of work took %llu ms",(unsigned long long)n); quick=n<=100; brisk=n<=45&&list_dir(ROOT "/data/app/el1/bundle/public").size()>20; return k<2?2:k<=4?k:k<=6?6:k<=9?8:12; }
/** Once HarmonyOS is up it needs much less, and time may run as fast as the processors allow: a look at how busy they are every 4 s (of the wall's clock).
 *  With Droidmony's own engine it then always runs as on the wall: at half the time 60 pictures in a second are 30, and every movement takes twice as long, just when an app is being loaded. Nobody is ended for being late any more (prepare.cc, msh.para). */
static std::atomic<bool> up{false};
static void governor(int most){ static const int steps[]={1,2,3,4,6,8,12}; unsigned long long b0=0,a0=0; int full=0,waits=0,rest=0; for(;;){ usleep((unsigned)((quick&&!up&&!brisk?start_look(slow):4000000)/slow)); unsigned long long v[8]={}; std::string s=read_file("/proc/stat"); if(sscanf(s.c_str(),"cpu %llu %llu %llu %llu %llu %llu %llu %llu",v,v+1,v+2,v+3,v+4,v+5,v+6,v+7)!=8)return; unsigned long long all=0; for(auto x:v)all+=x; unsigned long long busy=all-v[3]-v[4],d=all-a0; int load=a0&&d?(int)((busy-b0)*100/d):100; b0=busy; a0=all; if(!up){ if(brisk&&++waits>30)brisk=false; int k=brisk?1:quick?start_pace(slow,most,load,rest):most; if(slow!=k)slower(k); full=0; continue; } waits=0; if(quick){ if(slow!=1)slower(1); continue; } if(brisk)continue;
  int i=0; while(i<6&&steps[i]<slow)i++; full=load>=96?full+1:0; if(full>=3&&slow<most){ slower(steps[i+1]); full=0; } else if(i&&load*slow/steps[i-1]<88)slower(steps[i-1]); } }
/** The time of day would fall behind. It is not set at every small step: HarmonyOS tells its apps each time. */
static void set_day(bool now){ std::lock_guard<std::mutex> g(tm); if(!told)return; long long t=told+(long long)((counter()-since)*1000/counts()); timespec x; clock_gettime(CLOCK_REALTIME,&x); long long d=t-((long long)x.tv_sec*1000+x.tv_nsec/1000000); if(!now&&d<20000&&d>-20000)return; x={(time_t)(t/1000),(long)(t%1000)*1000000}; clock_settime(CLOCK_REALTIME,&x); }

// ---- programs ----
static std::mutex rm; static std::condition_variable rc; static std::map<pid_t,int> ended;
/** Everything that has lost its parent ends up here. */
static void reaper(){ for(;;){ int st; pid_t p=waitpid(-1,&st,0); if(p<0){ usleep(50000); continue; } std::lock_guard<std::mutex> g(rm); ended[p]=WIFEXITED(st)?WEXITSTATUS(st):128+WTERMSIG(st); if(ended.size()>4096)ended.erase(ended.begin()); rc.notify_all(); } }
static bool over(pid_t p,int wait,int*code=nullptr){ std::unique_lock<std::mutex> l(rm); bool k=rc.wait_for(l,std::chrono::milliseconds(wait),[&]{ return ended.count(p)>0; }); if(k&&code)*code=ended[p]; return k; }
static pid_t start(const std::vector<std::string>&a,const char*log,int out=-1){ if(log){ mkdirs(RUN); out=open(log,O_WRONLY|O_CREAT|O_APPEND|O_CLOEXEC,0644); } std::vector<char*> v; for(auto&s:a)v.push_back((char*)s.c_str()); v.push_back(nullptr); std::lock_guard<std::mutex> g(rm); pid_t p=fork(); if(!p){ setsid(); group_put(GROUPS "/cgroup.procs","0"); /* not in this program's group */ int z=open("/dev/null",O_RDONLY); dup2(z,0); if(out>=0){ dup2(out,1); dup2(out,2); } syscall(SYS_close_range,3u,~0u,0u); signal(SIGPIPE,SIG_DFL); sigset_t none; sigemptyset(&none); sigprocmask(SIG_SETMASK,&none,nullptr); char*e[]={(char*)"PATH=/system/bin:/bin",nullptr}; execve(v[0],v.data(),e); dprintf(2,"%s: %s\n",v[0],strerror(errno)); _exit(127); } ended.erase(p); if(log&&out>=0)close(out); return p; }
/** HarmonyOS' own developer shell has a number that lets bm, aa and the like do what they are asked (Logs.kt, token). */
static std::string token(){ std::string s=read_file(ROOT "/data/service/el0/access_token/nativetoken.json"); size_t i=s.find("\"hdcd\""); if(i==s.npos)return ""; size_t e=s.find('}',i),b=s.rfind('{',i),k=s.find("\"tokenId\"",b); if(k==s.npos||k>e)return ""; k=s.find_first_of("0123456789",k+9); return k==s.npos?"":"T"+std::to_string(strtoull(s.c_str()+k,nullptr,10))+":"; }
static std::string escape(const std::string&s){ std::string o; for(char c:s){ if(c=='\n')o+="\\n"; else if(c=='\\')o+="\\\\"; else if(c!='\r')o+=c; } return o; }
/** A command for the logs and for tests; `in` HarmonyOS or, with busybox, beside it. */
static std::string result(const std::string&cmd,bool in,int limit){ int p[2]; if(pipe2(p,O_CLOEXEC))return ""; pid_t k=in?start({RT,token()+ROOT,"/system/bin/sh","sh","-c",cmd},nullptr,p[1]):start({"/g/busybox","sh","-c",cmd},nullptr,p[1]); close(p[1]); std::string o; char b[8192]; uint64_t end=ms()+(uint64_t)limit; for(;;){ pollfd q={p[0],POLLIN,0}; uint64_t n=ms(); if(n>=end||poll(&q,1,(int)(end-n))<=0){ kill(-k,SIGKILL); break; } ssize_t r=read(p[0],b,sizeof b); if(r<=0)break; if(o.size()<4000000)o.append(b,(size_t)r); } close(p[0]); return o; }
static void command(std::string id,std::string cmd,bool in){ line("R "+id+" "+escape(result(cmd,in,120000))+"\n"); }

// ---- fingers and keys ----
struct Ev{ int64_t s,us; uint16_t type,code; int32_t v; }; static std::mutex im;
static void tell(int d,std::initializer_list<std::array<int,3>> l){ if(input[d]<0)return; std::vector<Ev> e; timespec t; clock_gettime(CLOCK_MONOTONIC,&t); for(auto&x:l)e.push_back({t.tv_sec,t.tv_nsec/1000,(uint16_t)x[0],(uint16_t)x[1],x[2]}); e.push_back({t.tv_sec,t.tv_nsec/1000,0,0,0}); (void)!write(input[d],e.data(),e.size()*sizeof(Ev)); }
static unsigned down; static int track;
static void finger(int s,bool up,int x,int y){ std::lock_guard<std::mutex> g(im); if(s<0||s>9||input[0]<0)return; unsigned bit=1u<<s,before=down; std::vector<Ev> e; timespec t; clock_gettime(CLOCK_MONOTONIC,&t); auto ev=[&](int ty,int c,int v){ e.push_back({t.tv_sec,t.tv_nsec/1000,(uint16_t)ty,(uint16_t)c,v}); };
  if(up){ if(!(down&bit))return; ev(3,ABS_MT_SLOT,s); ev(3,ABS_MT_TRACKING_ID,-1); down&=~bit; } else { ev(3,ABS_MT_SLOT,s); if(!(down&bit))ev(3,ABS_MT_TRACKING_ID,++track&0xffff); down|=bit; ev(3,ABS_MT_POSITION_X,x); ev(3,ABS_MT_POSITION_Y,y); if((down&-down)==bit){ ev(3,ABS_X,x); ev(3,ABS_Y,y); } } if(!before!=!down)ev(1,BTN_TOUCH,down?1:0); ev(0,0,0); (void)!write(input[0],e.data(),e.size()*sizeof(Ev)); }
static bool button(int c){ return (c>=113&&c<=116)||c==158; }
static void key(int c,int v){ std::lock_guard<std::mutex> g(im); if(c<0||c>248)return; if(button(c)){ tell(1,{{1,c,v}}); return; } if(input[2]<0){ input[2]=keyboard(); usleep(1200000); /* HarmonyOS has to see it first */ } if(c)tell(2,{{1,c,v}}); }
/** The mouse is there from its first step on, as HarmonyOS shows a pointer with it. */
static void mouse(std::initializer_list<std::array<int,3>> l){ std::lock_guard<std::mutex> g(im); if(input[0]<0)return; if(input[3]<0){ input[3]=input_device(3,"msh mouse","PROP=0\nEV=7\nKEY=1f0000 0 0 0 0\nREL=1943\n"); usleep(1200000); } std::vector<std::array<int,3>> v; for(auto&x:l)if(x[0]!=2||x[2])v.push_back(x); if(v.size()==1)tell(3,{v[0]}); else if(v.size()==2)tell(3,{v[0],v[1]}); else if(v.size()==3)tell(3,{v[0],v[1],v[2]}); else if(v.size()==4)tell(3,{v[0],v[1],v[2],v[3]}); }
/** The wheel in parts of a notch, 120 of them (REL_WHEEL_HI_RES), and its whole notches. */
static void wheel(int v,int h){ static int up,side; up+=v; side+=h; int a=up/120,b=side/120; up-=a*120; side-=b*120; mouse({{2,8,a},{2,11,v},{2,6,b},{2,12,h}}); }

// ---- what the app says ----
//   T SLOT X Y  U SLOT   a finger lies there, is lifted      K CODE 0|1     a key (the kernel's numbers)      P            the power button
//   B LEVEL STATE        the battery                         Z ZONE         the time zone                    OFF          switch HarmonyOS off
//   N MILLISECONDS       the time since 1970                 F              how many pictures -> frames N        H     switch the machine off at once
//   Q NAME BASE64  Q.    a secret of the security chip, and that was all (chip.h)
//   M DX DY  W V H       the mouse moves, its wheel turns  D BUTTON 0|1   a button of it: 0 left, 1 right, 2 in the middle
//   K 0 1                a keyboard is there, no key yet
//   S K                  the time runs at 1/K of the real one
//   V QUARTERS           so far the phone is turned        L 1..255        the brightness the phone has
//   C ID COMMAND         run it in HarmonyOS -> R ID OUTPUT  X ID COMMAND   the same beside HarmonyOS
static void off(){ if(stopping.exchange(true))return; std::thread([]{ app_event("state stopping"); pid_t l=start({RT,ROOT,"/system/bin/hilog","hilog","-x"},RUN "/hilog.log"); over(l,8000); start({RT,ROOT,"/system/bin/reboot","reboot","shutdown"},RUN "/off.log"); sleep(60); halt=true; }).detach(); }
static void order(const std::string&l){ int a=0,b=0,c=0; char k=l[0]; const char*r=l.c_str()+1; switch(k){ case 'T':if(sscanf(r,"%d %d %d",&a,&b,&c)==3)finger(a,false,b,c); return; case 'U':if(sscanf(r,"%d",&a)==1)finger(a,true,0,0); return; case 'K':if(sscanf(r,"%d %d",&a,&b)==2)key(a,b); return; case 'M':if(sscanf(r,"%d %d",&a,&b)==2)mouse({{2,0,a},{2,1,b}}); return; case 'W':if(sscanf(r,"%d %d",&a,&b)==2)wheel(a,b); return; case 'D':if(sscanf(r,"%d %d",&a,&b)==2&&a>=0&&a<5)mouse({{1,0x110+a,b?1:0}}); return; case 'P':key(KEY_POWER,1); usleep(80000); key(KEY_POWER,0); return; case 'B':if(sscanf(r,"%d %d",&a,&b)==2)set_battery(a,b); return; case 'Z':if(l.size()>2)set_zone(l.substr(2)); return; case 'N':{ long long t=atoll(r); if(t>1600000000000ll){ { std::lock_guard<std::mutex> g(tm); told=t; since=counter(); } set_day(true); } return; } case 'S':if(sscanf(r,"%d",&a)==1&&a!=slow)slower(a); return; case 'V':set_turn(atoi(r)); return; case 'L':set_light(atoi(r)); return; case 'F':app_event("frames %llu",(unsigned long long)frames); return; case 'O':off(); return; case 'H':halt=true; return;
    case 'Q':chip_order(l); return;
    case 'C': case 'X':{ size_t i=l.find(' ',2); if(i!=l.npos)std::thread(command,l.substr(2,i-2),l.substr(i+1),k=='C').detach(); return; } } }
static int port(const std::string&name){ for(auto&p:list_dir("/sys/class/virtio-ports")){ std::string n=read_file("/sys/class/virtio-ports/"+p+"/name"); if(n==name+"\n")return open(("/dev/"+p).c_str(),O_RDWR|O_CLOEXEC); } return -1; }
static void listen_app(){ std::string s; char b[4096]; for(;;){ int f=ctl; ssize_t n=read(f,b,sizeof b); if(n<=0){ usleep(200000); continue; } s.append(b,(size_t)n); size_t i=0,e; while((e=s.find('\n',i))!=s.npos){ if(e>i)order(s.substr(i,e-i)); i=e+1; } s.erase(0,i); if(s.size()>1000000)s.clear(); } }

// ---- the machine ----
static bool mnt(const char*what,const std::string&at,const char*type,unsigned long fl=0,const char*o=nullptr){ mkdirs(at); if(!mount(what,at.c_str(),type,fl,o))return true; say("mount %s: %s",at.c_str(),strerror(errno)); return false; }
static std::string disk(const std::string&serial){ for(auto&n:list_dir("/sys/block"))if(n.rfind("vd",0)==0&&read_file("/sys/block/"+n+"/serial")==serial)return "/dev/"+n; return ""; }
static void put(const char*p,const char*s);
static void put(const char*p,const char*s){ int f=open(p,O_WRONLY|O_CLOEXEC); if(f<0||write(f,s,strlen(s))<0)say("%s: %s",p,strerror(errno)); if(f>=0)close(f); }
static void net(){ int s=socket(AF_INET,SOCK_DGRAM|SOCK_CLOEXEC,0); auto up=[&](const char*n,const char*ip,const char*mask){ ifreq r{}; strcpy(r.ifr_name,n); auto a=(sockaddr_in*)&r.ifr_addr; a->sin_family=AF_INET; if(ip){ inet_aton(ip,&a->sin_addr); if(ioctl(s,SIOCSIFADDR,&r))say("%s: %s",n,strerror(errno)); inet_aton(mask,&a->sin_addr); ioctl(s,SIOCSIFNETMASK,&r); } ioctl(s,SIOCGIFFLAGS,&r); r.ifr_flags|=IFF_UP|IFF_RUNNING; ioctl(s,SIOCSIFFLAGS,&r); };
  up("lo",nullptr,nullptr); up("eth0",IP,"255.255.255.0"); rtentry r{}; auto g=(sockaddr_in*)&r.rt_gateway; g->sin_family=AF_INET; inet_aton(GW,&g->sin_addr); ((sockaddr_in*)&r.rt_dst)->sin_family=((sockaddr_in*)&r.rt_genmask)->sin_family=AF_INET; r.rt_flags=RTF_UP|RTF_GATEWAY; if(ioctl(s,SIOCADDRT,&r))say("route: %s",strerror(errno)); close(s); }
/** Memory that is not used for the moment is kept compressed: iOS gives an app little. */
static void swap(){ struct sysinfo i; sysinfo(&i); char b[40]; snprintf(b,40,"%llu",(unsigned long long)i.totalram*i.mem_unit*3/2); put("/sys/block/zram0/comp_algorithm","lz4"); put("/sys/block/zram0/disksize",b); int f=open("/dev/zram0",O_RDWR|O_CLOEXEC); if(f<0)return; union{ char c[4096]; uint32_t w[1024]; } h; memset(&h,0,sizeof h); h.w[256]=1; h.w[257]=(uint32_t)(strtoull(b,nullptr,10)/4096-1); memcpy(h.c+4086,"SWAPSPACE2",10); bool ok=write(f,&h,4096)==4096; fsync(f); close(f); if(!ok||swapon("/dev/zram0",0))say("swap: %s",strerror(errno)); put("/proc/sys/vm/swappiness","150"); put("/proc/sys/vm/page-cluster","0"); }
static void end(const char*why){ say("%s",why); app_event("state off"); kill(-1,SIGTERM); usleep(300000); kill(-1,SIGKILL); usleep(200000); sync(); umount2(RUN,MNT_DETACH); for(auto p:{"system","chip_prod","sys_prod","vendor","cust"})umount2((std::string(ROOT "/")+p).c_str(),MNT_DETACH); if(umount2("/drmy",0))mount(nullptr,"/drmy",nullptr,MS_REMOUNT|MS_RDONLY,nullptr); sync(); usleep(100000); reboot(LINUX_REBOOT_CMD_POWER_OFF); for(;;)pause(); }
static void fail(const char*why){ app_event("error %s",why); sleep(1); end(why); }

/** What the security chip needs, before anything of HarmonyOS asks it. Without the app's part HarmonyOS starts all the same, and the next start asks again. */
static void chip(){ if(!chip_keys())say("the security chip has no keys: %s",strerror(errno)); for(int i=0;i<300&&!chip_whole();i++){ if(i%100==0)app_event("chip?"); usleep(100000); } if(!chip_whole())say("the app sent no certificates for the security chip"); }
/** HarmonyOS' boot film for the app, once: it keeps it. */
static void film(){ std::string p=film_file(); if(p.empty()){ say("the firmware has no boot film the app could play"); return; } std::string n=film_name(p),has=conf.get("film"); if(has==n||has=="no-"+n)return; std::thread([p,n]{ std::string d=read_file(p),o; static const char a[]="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"; app_event("film %s %s %zu",n.c_str(),p.substr(p.size()-3).c_str(),d.size());
  for(size_t i=0;i<d.size();){ size_t e=std::min(d.size(),i+24576); o="film+ "; for(;i<e;i+=3){ uint32_t v=(uint32_t)(uint8_t)d[i]<<16|(i+1<e?(uint32_t)(uint8_t)d[i+1]<<8:0)|(i+2<e?(uint8_t)d[i+2]:0); o+=a[v>>18]; o+=a[v>>12&63]; o+=i+1<e?a[v>>6&63]:'='; o+=i+2<e?a[v&63]:'='; } line(o+"\n"); } app_event("film."); say("the boot film: %s, %zu bytes",p.c_str(),d.size()); }).detach(); }

static int app_count(){ int n=0; for(auto p:{"system/etc/app/install_list.json","sys_prod/etc/app/install_list.json","sys_prod/variant/region_comm/china/etc/app/install_list.json"}){ std::string s=read_file(std::string(ROOT "/")+p); for(size_t i=0;(i=s.find("\"app_dir\"",i))!=s.npos;i++)n++; } return n; }
static bool running(const char*name){ for(auto&p:list_dir("/proc"))if(isdigit((unsigned char)p[0])&&read_file("/proc/"+p+"/comm")==std::string(name)+"\n")return true; return false; }

/** Which of the new things a start is tried with. If HarmonyOS does not get to its desktop, the next try leaves one more out: the glass and the priority of what draws, then the groups of the processors. What has worked is kept until the app is another one or the user has chosen another glass. */
struct Trial{ std::string key; const char*file=BASE "/trial"; Trial(){ key="8-"+conf.get("glass","1"); careful=0; char k[40]="",how[12]=""; int n=0; std::string s=read_file(file); if(sscanf(s.c_str(),"%39s %d %11s",k,&n,how)==3&&key==k)careful=std::min(2,std::max(0,n)+(std::string(how)=="bad"?1:0)); }
  void is(const char*how){ write_file(file,key+" "+std::to_string(careful)+" "+how+"\n"); } };
/** The programs of HarmonyOS that have crashed since then, those with the most crashes first. */
static std::string crashes(time_t since){ std::map<std::string,int> m; std::string d=ROOT "/data/log/faultlog/faultlogger"; for(auto&f:list_dir(d)){ struct stat s; if(stat((d+"/"+f).c_str(),&s)||s.st_mtime<since)continue; size_t a=f.find('-'),b=a==f.npos?a:f.find('-',a+1); if(b!=f.npos)m[f.substr(a+1,b-a-1)]++; } std::vector<std::pair<int,std::string>> v; for(auto&[n,k]:m)v.push_back({-k,n}); std::sort(v.begin(),v.end()); std::string o; for(size_t i=0;i<v.size()&&i<4;i++)o+=(i?", ":"")+v[i].second+" x"+std::to_string(-v[i].first); return o; }
/** For the log: which programs keep the processors busy once the desktop is there, and how many pictures are shown meanwhile. */
static void busiest(int every){ setpriority(PRIO_PROCESS,(id_t)syscall(SYS_gettid),19); std::map<std::string,unsigned long long> was; unsigned long long b0=0,a0=0; uint64_t f0=0,t0=0; for(int k=0;k<=20&&up;k++){ std::map<std::string,unsigned long long> is; std::vector<std::pair<unsigned long long,std::string>> v; unsigned long long x[8]={}; sscanf(read_file("/proc/stat").c_str(),"cpu %llu %llu %llu %llu %llu %llu %llu %llu",x,x+1,x+2,x+3,x+4,x+5,x+6,x+7); unsigned long long all=0; for(auto y:x)all+=y; unsigned long long busy=all-x[3]-x[4]; const uint64_t f=frames,t=ms();
  for(auto&p:list_dir("/proc"))if(isdigit((unsigned char)p[0])){ std::string s=read_file("/proc/"+p+"/stat"); size_t a=s.find('('),e=s.rfind(')'); unsigned long long u=0,q=0; if(e==s.npos||sscanf(s.c_str()+e+1," %*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %llu %llu",&u,&q)!=2)continue; std::string n=s.substr(a+1,e-a-1)+" "+p; is[n]=u+q; if(k){ auto w=was.find(n); unsigned long long d=u+q-(w==was.end()?0:w->second); if(d&&d<1u<<30)v.push_back({d,n}); } }
  if(k&&all>a0){ std::sort(v.rbegin(),v.rend()); std::string o; char b[80]; for(size_t i=0;i<v.size()&&i<7;i++){ snprintf(b,80,"%s%s %.0f%%",i?", ":"",v[i].second.c_str(),(double)v[i].first*100/(double)(all-a0)); o+=b; } std::string m=read_file("/proc/meminfo"); size_t i=m.find("MemAvailable:"); long left=i==m.npos?0:atol(m.c_str()+i+13)/1024; say("busy %.0f%%, %.1f pictures/s, %ld MB left: %s",(double)(busy-b0)*100/(double)(all-a0),(double)(f-f0)*1000/(double)(t-t0),left,o.c_str()); if(!(k&3)){ std::string l=result(std::string(RT)+" -l " ROOT,false,5000); while(!l.empty()&&l.back()=='\n')l.pop_back(); say("libraries: %s",l.c_str()); } } was=is; b0=busy; a0=all; f0=f; t0=t; for(int i=0;i<every&&up;i++)sleep(1); } }
/** Watches the programs in front as long as HarmonyOS runs (frozen.h). */
static void standing(){ int told=0; stills.clear(); while(up){ sleep(2); std::vector<int> v; std::string s=read_file(GROUPS "/top-app/cgroup.procs"); for(size_t i=0;i<s.size();){ v.push_back(atoi(s.c_str()+i)); i=s.find('\n',i); if(i==s.npos)break; i++; }
    frozen_look(v,[&](int p,long n){ say("%s %d stands still, its main thread in call %ld",name_of(p).c_str(),p,n); if(told++>=6)return; std::thread([p]{ std::string o=result("/proc/1/exe --frozen "+std::to_string(p),false,20000); for(size_t i=0;i<o.size();){ size_t e=o.find('\n',i); if(e==o.npos)e=o.size(); if(e>i)say("| %s",o.substr(i,e-i).c_str()); i=e+1; } }).detach(); },
      [&](int p,uint64_t a){ char h[24]; snprintf(h,24,"%llx",(unsigned long long)a); std::string o=result(std::string(RT)+" -g " ROOT " "+h,false,5000); for(auto&c:o)if(c=='\n')c=' '; if(o.find("waits for no answer")==o.npos)say("%s %d gets no answer: %s",name_of(p).c_str(),p,o.c_str()); }); } }
static std::atomic<bool> complete{false},asking{false}; static const char*const FIRST=BASE "/first",*const APPS=BASE "/apps";
/** One run of HarmonyOS; true if it wants to be switched off. */
static bool once(){ app_event("state preparing"); const First first=first_look(FIRST,ROOT "/data"); if(first==FIRST_CLEAN){ say("the first start was broken off and got nowhere: once more with empty data"); app_event("state cleaning"); prepare_anew(); first_clean(BASE,{ROOT "/data",BASE "/up",BASE "/work"}); app_event("state preparing"); } bool begun=first!=FIRST_DONE; const int had=std::max(0,first_apps(ROOT "/data")); static const Picked pick=pick_apps(conf); { static bool told; if(!told&&pick.of){ told=true; line("offer "+std::to_string(pick.always)+" "+pick.offer+"\n"); } } const bool more=pick.on&&pick_look(APPS,pick.list,pick.whole,first); if(more!=(conf.num("more",0)==1)){ prepare_anew(); conf.m["more"]=more?"1":"0"; } if(pick.on)say("apps: %d of %d chosen, besides %d that are always there%s",pick.many,pick.of,pick.always,more?": HarmonyOS looks through its list again":""); else if(begun)unlink(APPS); Watch watch; static int hung; unsigned long long b0=0,a0=0; Trial trial; if(careful)say("the last start did not get to the desktop: more careful, %d",careful); if(!prepare(conf))fail("the firmware could not be laid out"); bool groups=careful<2&&groups_open(); if(!groups)groups_close(); if(groups)group_put(GROUPS "/graphic/cgroup.procs","1"); /* this program shows the pictures and passes on the fingers */ film(); chip(); app_event("state starting"); app_event("installs %d",begun?1:more?2:0); pid_t d=start({RT,"-d",ROOT},RUN "/d.log"); uint64_t magic=0; for(int i=0;i<200&&!magic;i++){ usleep(50000); std::string a; int f=open(RUN "/arena",O_RDONLY|O_CLOEXEC); if(f>=0){ if(read(f,&magic,8)!=8)magic=0; close(f); } if(over(d,0)){ say("%s",read_file(RUN "/d.log").c_str()); fail("the runtime's helper has ended"); } } usleep(300000); if(!magic||!screen_listen(magic))fail("the runtime does not start");
  pid_t p=start({RT,"1" ROOT,"/system/bin/init","/bin/init","--second-stage","0"},RUN "/init.log"); say("HarmonyOS starts (%d)",p); bool shown=false,drawn=false; uint64_t last=0; int code=0,apps=-1; const int all=app_count(); uint64_t from=ms(); bool lives=false; int gone=0,after=0; complete=false; const time_t day=time(nullptr); uint64_t home=0,done=0,news=from; bool bare=false,late=false,fine=false; for(int k=0;!over(p,500,&code);k++){ if(halt){ code=43; break; } if(k%4)continue; if(groups&&(!shown||k%12==0)){ groups_rest(); if(int n=groups_sort(careful<1))say("%d threads that draw go first",n); } if(shown&&groups&&(after+=2)%60==40&&after<300)say("groups: %s",groups_tell().c_str());
    // what HarmonyOS calls a panic (its desktop has ended four times) leaves init behind, alone
    if(running("samgr")){ lives=true; gone=0; } else if(lives&&++gone==8){ say("HarmonyOS has given up"); break; }
    if(shown){ if(!fine&&ms()-done>60000){ fine=true; trial.is("good"); } continue; }
    // the boot film tells nothing for minutes, so the app shows how many of the apps are installed
    int n=std::max(0,first_apps(ROOT "/data")); if(n>apps){ apps=n; news=ms(); app_event("apps %d %d",n,all); } const uint64_t t=ms();
    // HarmonyOS says itself when it is done; its film may stay longer than that, or be over so soon that nobody here has seen it
    if(t-from>20000&&k%12==0&&!complete&&!asking.exchange(true))std::thread([]{ if(result("param get bootevent.boot.completed",true,8000).rfind("true",0)==0)complete=true; asking=false; }).detach(); if(complete&&!done)done=t;
    if(!home&&(running("com.ohos.sceneb")||running("ohos.sceneboard")))home=t; if(home&&!bare&&t-home>45000){ bare=true; app_event("reveal"); say("the desktop is there, but not the end of the start: %s",crashes(day).c_str()); } /* the app shows what is really on the screen */
    if(begun&&(home||complete)){ begun=false; write_file(FIRST,"done\n"); }
    // what the app shows meanwhile: seconds, programs, how busy the processors are (%), the memory that is left (MB), whether the desktop runs
    { int p=0; for(auto&q:list_dir("/proc"))p+=isdigit((unsigned char)q[0])!=0; unsigned long long x[8]={},sum=0; sscanf(read_file("/proc/stat").c_str(),"cpu %llu %llu %llu %llu %llu %llu %llu %llu",x,x+1,x+2,x+3,x+4,x+5,x+6,x+7); for(auto y:x)sum+=y; unsigned long long b=sum-x[3]-x[4]; int load=a0&&sum>a0?(int)((b-b0)*100/(sum-a0)):100; b0=b; a0=sum; std::string m=read_file("/proc/meminfo"); size_t i=m.find("MemAvailable:"); watch.look(counter()/(counts()/1000),n,p,load); app_event("boot %d %d %d %ld %d",(int)(watch.t/1000),p,load,i==m.npos?0:atol(m.c_str()+i+13)/1024,home?1:0);
      if((quick||conf.num("jit",0))&&!home&&!complete&&watch.stuck()){ say("the start hangs after %d s, with %d apps, %d programs, processors %d%% busy; crashed: %s",(int)(watch.t/1000),n,p,load,crashes(day).c_str()); if(hung++<2)break; app_event("stuck %s",crashes(day).c_str()); watch.news=watch.idle=watch.t; } }
    if(!late&&t-news>150000){ late=true; trial.is("bad"); say("the start takes long; crashed: %s",crashes(day).c_str()); } bool film=running("bootanimation"); drawn|=film; if(film)last=frames; if((drawn&&!film&&frames>last+2)||(done&&t-done>4000)){ shown=up=true; hung=0; done=t; if(begun){ begun=false; write_file(FIRST,"done\n"); } if(pick.on){ if(pick_done(APPS,pick.list,more))app_event("chosen"); if(more||first!=FIRST_DONE)say("apps: %d before, %d now",had,first_apps(ROOT "/data")); } app_event("state running"); std::thread(busiest,30).detach(); if(groups)std::thread(standing).detach(); say("HarmonyOS has started: %llu s",(unsigned long long)(ms()-from)/1000); } } say("HarmonyOS has ended: %d",code); if(code==127||!frames)say("%s",read_file(RUN "/init.log").c_str());
  if(!shown)brisk=false; if(!fine){ if(code!=43&&!stopping&&!halt){ std::string c=crashes(day); trial.is("bad"); say("crashed: %s",c.c_str()); app_event("again %s",c.c_str()); } } up=false; kill(-1,SIGKILL); over(d,2000); down=0; screen_forget(); return code==43||stopping; }

int main(int n,char**a){ if(n>1&&!strcmp(a[1],"--adjust"))return adjust_main(n,a); if(n>2&&!strcmp(a[1],"--frozen"))return frozen_main(atoi(a[2])); if(getpid()!=1){ fprintf(stderr,"this is the first program of a virtual machine\n"); return 2; }
  // the engine knows what it has translated by its address too: a library that lies at the same place in every program is translated once, not once for each
  personality(ADDR_NO_RANDOMIZE); umask(0); signal(SIGPIPE,SIG_IGN); mnt("proc","/proc","proc"); mnt("sys","/sys","sysfs"); mnt("dev","/dev","devtmpfs"); mkdir("/dev/pts",0755); mnt("devpts","/dev/pts","devpts",0,"mode=0620,ptmxmode=0666"); mkdir("/dev/shm",01777); mnt("shm","/dev/shm","tmpfs"); mnt("debugfs","/sys/kernel/debug","debugfs"); mnt("cgroup2","/sys/fs/cgroup","cgroup2"); if(!exists("/dev/fd"))(void)!symlink("/proc/self/fd","/dev/fd");
  put("/proc/sys/kernel/printk_devkmsg","on\n"); std::thread(reaper).detach(); { std::string l=read_file("/proc/cmdline"),w; auto word=[&]{ if(w.rfind("drmy.",0)==0){ size_t q=w.find('='); std::string v,x=q==w.npos?"1":w.substr(q+1); for(size_t i=0;i<x.size();i++)if(x[i]=='%'&&i+2<x.size()){ v+=(char)strtol(x.substr(i+1,2).c_str(),nullptr,16); i+=2; } else v+=x[i]; conf.m[w.substr(5,q==w.npos?w.npos:q-5)]=v; } w.clear(); }; for(char c:l)if(isspace((unsigned char)c))word(); else w+=c; word(); }
  for(int i=0;i<50&&ctl<0;i++){ ctl=port("moe.n4tsu.droidmony.ctl"); if(ctl<0)usleep(50000); } snd=port("moe.n4tsu.droidmony.snd"); int parts=-1; for(int i=0;i<20&&parts<0;i++){ parts=port("moe.n4tsu.droidmony.dev"); if(parts<0)usleep(50000); } phone_open(parts); app_event("hello 1");
  // the fences of the pictures: a timeline that the processor moves (drivers/link.h)
  { int f=open("/dev/sw_sync",O_CREAT|O_WRONLY|O_CLOEXEC,0666); if(f>=0)close(f); if(mount("/sys/kernel/debug/sync/sw_sync","/dev/sw_sync",nullptr,MS_BIND,nullptr))say("sw_sync: %s",strerror(errno)); chmod("/sys/kernel/debug/sync/sw_sync",0666); chmod("/dev/udmabuf",0666); chmod("/dev/dma_heap/system",0666); if(!conf.get("rows").empty()){ unlink("/dev/dma_heap/system"); /* what the chip can not see is of no use as a picture: they all come from screen.cc */ } }
  rlimit r{1048576,1048576}; setrlimit(RLIMIT_NOFILE,&r); r={RLIM_INFINITY,RLIM_INFINITY}; setrlimit(RLIMIT_MEMLOCK,&r); put("/proc/sys/vm/max_map_count","1048576"); put("/proc/sys/net/unix/max_dgram_qlen","1024"); put("/proc/sys/net/core/wmem_max","4194304"); /* files on their way between programs: runtime/binder.cc */ put("/proc/sys/vm/overcommit_memory","1"); put("/proc/sys/fs/inotify/max_user_watches","524288"); put("/proc/sys/fs/inotify/max_user_instances","8192"); put("/sys/module/udmabuf/parameters/size_limit_mb","512"); swap(); net();
  auto need=[&](const char*s,const char*at,const char*type,unsigned long fl,const char*o){ std::string d; for(int i=0;i<40&&(d=disk(s)).empty();i++)usleep(50000); return !d.empty()&&mnt(d.c_str(),at,type,fl,o); };
  if(!need("guest","/g","erofs",MS_RDONLY,nullptr))fail("Droidmony's own files are missing"); for(auto p:{"system","chip_prod","sys_prod","vendor","cust"}){ const bool must=strcmp(p,"cust"); std::string d=disk(p),at=std::string("/fw/")+p; for(int i=0;must&&d.empty()&&i<40;i++){ usleep(50000); d=disk(p); } if(d.empty()&&!must)continue; mkdirs(at); std::string why=d.empty()?"not there":image_mount(d.c_str(),at.c_str()); if(why.empty())continue; say("the firmware's %s: %s",p,why.c_str()); if(must)fail((std::string("the firmware's ")+p+" can not be read ("+why+")").c_str()); } if(!need("data","/drmy","ext4",MS_NOATIME,"lazytime,commit=15"))fail("the data can not be read");
  { std::string d=device_type(),k=conf.get("kind"); say("the firmware is for: %s",d.empty()?"?":d.c_str()); if(!k.empty()&&!d.empty()&&(d=="2in1")!=(k=="pc"))fail(k=="pc"?"This firmware is not one of a computer. Remove it and take that of the MateBook. 这不是电脑版的固件，请删除后改用MateBook的固件。":"This is the firmware of a computer. Remove it and choose Computer before the download. 这是电脑版的固件，请删除后先选择“电脑版”再下载。"); }
  // the firmware's few absolute links lead from the kernel's root
  mkdirs(ROOT); for(auto d:{"system","vendor","sys_prod","chip_prod","cust","data"})(void)!symlink((std::string(ROOT "/")+d).c_str(),(std::string("/")+d).c_str());
  layers=conf.num("layers",0)==1; if(!screen_open(conf.num("w",720),conf.num("h",1560),conf.num("hz",60),conf.num("dpi",320)))fail("no screen"); chmod("/dev/dri",0755); chmod("/dev/dri/renderD128",0666); std::thread(listen_app).detach(); { int k=(int)conf.num("slow",0); int most=k>0?k:pace(); slower(brisk?1:most); if(k<=0)std::thread(governor,most).detach(); } std::thread([]{ for(;;){ sleep(2); set_day(false); } }).detach();
  for(int quick=0;;){ uint64_t t=ms(); if(once())end("HarmonyOS is switched off"); if(halt)end("switched off"); quick=ms()-t<60000?quick+1:0; if(quick==3)fail("HarmonyOS does not start"); } }

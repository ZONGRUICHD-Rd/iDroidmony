// Who gets the processors when there are not enough of them. HarmonyOS sorts its programs into groups (/dev/cpuctl: the app in front, the graphics, the background ...) and writes each program's number into a file there. On Android those are plain files that
// nobody reads, for an app may mount nothing; here they are the kernel's own groups, and what is in front goes before what is not. Included by host.cc and by the test, ios/test/groups.cc
#pragma once
#include "host.h"
#include <sched.h>
#include <map>
#include <set>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#define GROUPS ROOT "/dev/cpuctl"
/** 1024 is what a single thread outside of all groups has. A group shares its number among the processors its threads run on, so those in front need a multiple of it. */
static const std::map<std::string,int> group_shares={{"graphic",16384},{"graphic-high",16384},{"graphic-normal",8192},{"rt",16384},{"top-app",12288},{"boost",12288},{"foreground-app",12288},{"self-render",8192},{"foreground",6144},{"nap-foreground",2048},{"system",2048},{"key-background",1024},{"system-background",768},{"opt-background",512},{"background",512},{"nap-background",256},{"low-background",256},{"dm-start",6144},{"dm-system",4096},{"dm-apps",1024}}; // dm-: Droidmony's own, for those HarmonyOS puts nowhere (groups_rest)
static bool group_put(const std::string&p,const std::string&s){ int f=open(p.c_str(),O_WRONLY|O_CLOEXEC); if(f<0)return false; bool k=write(f,s.data(),s.size())==(ssize_t)s.size(); close(f); return k; }
/** A group only decides who gets how much; whoever wakes up may still wait until the kernel's next beat (10 ms), more than half a picture. What puts the screen together has little to do each time and goes before all others at once. The kernel leaves the others 5 %. */
static bool urgent(pid_t thread){ sched_param p{1}; return !syscall(SYS_sched_setscheduler,thread,SCHED_RR|0x40000000 /* its children are ordinary again */,&p); } // musl has no function for it
/** Before HarmonyOS starts. Its own mkdir then finds them there, which it takes for a success. */
static bool groups_open(){ struct statfs s; if(statfs(GROUPS,&s)||s.f_type!=0x27e0eb){ if(mount("cgroup",GROUPS,"cgroup",0,"cpu")){ say("groups: %s",strerror(errno)); return false; } } bool ok=true; for(auto&[g,n]:group_shares){ std::string d=std::string(GROUPS "/")+g; mkdir(d.c_str(),0755); ok&=group_put(d+"/cpu.shares",std::to_string(n)); } if(!ok)say("groups: the shares can not be set: %s",strerror(errno)); return ok; }
/** Plain files again, which nobody reads. */
static void groups_close(){ struct statfs s; if(!statfs(GROUPS,&s)&&s.f_type==0x27e0eb)umount2(GROUPS,MNT_DETACH); }
/** The group of a program: "" outside of all, "?" if it has ended. */
static std::string group_of(const std::string&pid){ std::string s=read_file("/proc/"+pid+"/cgroup"); for(size_t i=0;i<s.size();){ size_t e=s.find('\n',i); if(e==s.npos)e=s.size(); std::string l=s.substr(i,e-i); i=e+1; size_t k=l.find(":cpu:/"); if(k!=l.npos)return l.substr(k+6); } return "?"; }
/** What draws the screen and takes the fingers is put in place in any case, as soon as it is there; the apps are HarmonyOS' to sort. One that HarmonyOS has put somewhere stays there. `first`: the threads of its screen program that make each picture go before all others, too; how many are new to that. */
static bool unsorted(const std::string&g){ return g.empty()||!g.compare(0,3,"dm-"); }
static int groups_sort(bool first=false){ static const std::set<std::string> drawing={"render_service","RSUniRenderThre","RSHardwareThrea","VSyncGenerator"}; int n=0; static const std::map<std::string,const char*> known={{"render_service","graphic"},{"composer_host","graphic"},{"allocator_host","graphic"},{"multimodalinput","boost"},{"com.ohos.sceneb","top-app"},{"ohos.sceneboard","top-app"}};
  for(auto&p:list_dir("/proc"))if(isdigit((unsigned char)p[0])){ std::string c=read_file("/proc/"+p+"/comm"); if(!c.empty())c.pop_back(); auto k=known.find(c); if(k!=known.end()&&unsorted(group_of(p)))group_put(std::string(GROUPS "/")+k->second+"/cgroup.procs",p);
    if(first&&c=="render_service")for(auto&t:list_dir("/proc/"+p+"/task")){ std::string d=read_file("/proc/"+p+"/task/"+t+"/comm"); if(!d.empty())d.pop_back(); pid_t i=atoi(t.c_str()); if(drawing.count(d)&&(syscall(SYS_sched_getscheduler,i)&15)!=SCHED_RR&&urgent(i))n++; } }
  return n; }
/** The processors that are slower than the fastest, or none if all are alike. */
static cpu_set_t slow_ones(){ cpu_set_t s; CPU_ZERO(&s); int n=(int)sysconf(_SC_NPROCESSORS_CONF),most=0; std::vector<int> c; for(int i=0;i<n;i++){ c.push_back(atoi(read_file("/sys/devices/system/cpu/cpu"+std::to_string(i)+"/cpu_capacity").c_str())); most=std::max(most,c.back()); } for(int i=0;i<n;i++){ if(c[(size_t)i]<most)CPU_SET(i,&s); } return s; }
/** With all of its apps HarmonyOS has more than 170 programs that it puts into no group. Outside of all groups each of their threads weighs 1024 for itself, and a dozen of them that wake up at once got as much as the app in front. So they get groups of their own: the services together a third of what is in front has,
 *  apps nobody looks at a twelfth, and one that is being started (what the spawners make is where they are) half until HarmonyOS has sorted it. Who only writes down what the others do goes into the background, to the slower processors. HarmonyOS may put each of them elsewhere at any time. How many were moved. */
static int groups_rest(){ static const std::set<std::string> asked={"foundation","samgr","hdf_devmgr","hwservicemanage"},spawn={"appspawn","nwebspawn","cjappspawn","hybridspawn","nativespawn"},writes={"hiview","hilogd","hidumper_servic","hidumper","faultloggerd","hiprofilerd","hiebpf","hitrace_service","xperf","analytics_servi","hiperf"};
  static std::set<std::string> kernel; static std::map<std::string,time_t> born; static const cpu_set_t slower_ones=slow_ones(); int n=0; timespec t; clock_gettime(CLOCK_MONOTONIC,&t); auto each=[](const char*g,auto f){ std::string s=read_file(std::string(GROUPS)+g+"/cgroup.procs"); for(size_t i=0;i<s.size();){ size_t e=s.find('\n',i); if(e==s.npos)e=s.size(); if(e>i)f(s.substr(i,e-i)); i=e+1; } }; auto comm=[](const std::string&p){ std::string c=read_file("/proc/"+p+"/comm"); if(!c.empty())c.pop_back(); return c; };
  auto app=[](const std::string&p){ struct stat s; return !stat(("/proc/"+p).c_str(),&s)&&s.st_uid>=20010000; }; auto to=[&](const char*g,const std::string&p){ n+=group_put(std::string(GROUPS "/")+g+"/cgroup.procs",p); }; const std::string me=std::to_string(getpid());
  each("",[&](const std::string&p){ if(p==me||kernel.count(p))return; if(read_file("/proc/"+p+"/cmdline").empty()){ if(read_file("/proc/"+p+"/status").find("\nVmSize:")==std::string::npos)kernel.insert(p); return; } std::string c=comm(p); if(writes.count(c)){ to("background",p); pid_t i=atoi(p.c_str()); setpriority(PRIO_PROCESS,(id_t)i,10); if(CPU_COUNT(&slower_ones))for(auto&k:list_dir("/proc/"+p+"/task"))sched_setaffinity(atoi(k.c_str()),sizeof slower_ones,&slower_ones); } else to(asked.count(c)?"foreground":spawn.count(c)?"dm-start":app(p)?"dm-apps":"dm-system",p); });
  std::map<std::string,time_t> now; each("/dm-start",[&](const std::string&p){ if(spawn.count(comm(p)))return; auto b=born.find(p); time_t at=b==born.end()?t.tv_sec:b->second; if(t.tv_sec-at>=12)to(app(p)?"dm-apps":"dm-system",p); else now[p]=at; }); born=now;
  each("/dm-system",[&](const std::string&p){ std::string c=comm(p); if(asked.count(c)||spawn.count(c))to(asked.count(c)?"foreground":"dm-start",p); else if(writes.count(c)){ to("background",p); setpriority(PRIO_PROCESS,(id_t)atoi(p.c_str()),10); if(CPU_COUNT(&slower_ones))for(auto&k:list_dir("/proc/"+p+"/task"))sched_setaffinity(atoi(k.c_str()),sizeof slower_ones,&slower_ones); } }); return n; }
/** For the log: how many programs are in which. */
static std::string groups_tell(){ std::string o; auto n=[](const std::string&d){ std::string s=read_file(d+"/cgroup.procs"); size_t k=0; for(char c:s)k+=c=='\n'; return std::to_string(k); }; o="none "+n(GROUPS); for(auto&g:list_dir(GROUPS)){ struct stat s; std::string d=std::string(GROUPS "/")+g; if(!stat(d.c_str(),&s)&&S_ISDIR(s.st_mode)){ std::string k=n(d); if(k!="0")o+=", "+g+" "+k; } } return o; }

// Whether the kernel's groups (ios/guest/groups.h) do what they are for: programs that calculate without end, some in front, some in the background and some in no group, and what each gets. The first program of a virtual machine with ios/guest's kernel.
#include "../guest/groups.h"
#include <sched.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <linux/reboot.h>
#include <sys/prctl.h>
void say(const char*f,...){ va_list a; va_start(a,f); vprintf(f,a); va_end(a); printf("\n"); fflush(stdout); }
std::string read_file(const std::string&p){ std::string s; int f=open(p.c_str(),O_RDONLY|O_CLOEXEC); if(f<0)return s; char b[4096]; ssize_t n; while((n=read(f,b,sizeof b))>0)s.append(b,(size_t)n); close(f); return s; }
#include <dirent.h>
std::vector<std::string> list_dir(const std::string&p){ std::vector<std::string> v; if(DIR*d=opendir(p.c_str())){ while(dirent*e=readdir(d))if(e->d_name[0]!='.')v.push_back(e->d_name); closedir(d); } return v; }
static pid_t busy(const char*name,const char*group,int threads=1,uid_t who=0){ pid_t p=fork(); if(!p){ prctl(PR_SET_NAME,name); if(who&&setuid(who))_exit(1); if(!threads)for(;;)pause(); for(int i=1;i<threads;i++)if(!fork())break; volatile unsigned x=0; for(;;)x=x+1; } if(group)group_put(std::string(GROUPS "/")+group+"/cgroup.procs",std::to_string(p)); return p; }
static double used(pid_t p){ std::string s=read_file("/proc/"+std::to_string(p)+"/stat"); size_t i=s.rfind(')'); unsigned long long u=0,k=0; sscanf(s.c_str()+i+1," %*c %*d %*d %*d %*d %*d %*u %*u %*u %*u %*u %llu %llu",&u,&k); return (double)(u+k)/sysconf(_SC_CLK_TCK); }
static void wait_ms(long n){ timespec t={n/1000,n%1000*1000000}; nanosleep(&t,nullptr); }
int main(){ mkdir("/proc",0755); mkdir("/sys",0755); mkdir("/dev",0755); mount("p","/proc","proc",0,nullptr); mount("s","/sys","sysfs",0,nullptr); mount("cgroup2","/sys/fs/cgroup","cgroup2",0,nullptr); if(mount("d","/dev","devtmpfs",0,nullptr))perror("dev"); int c=open("/dev/console",O_RDWR); dup2(c,0); dup2(c,1); dup2(c,2);
  for(std::string d=ROOT "/dev/cpuctl",x;;){ size_t i=1; for(;(i=d.find('/',i))!=d.npos;i++)mkdir(d.substr(0,i).c_str(),0755); mkdir(d.c_str(),0755); break; }
  say("autogroup: %s",read_file("/proc/sys/kernel/sched_autogroup_enabled").c_str()); bool ok=groups_open(); say("open: %d, again: %d",ok,groups_open()); std::string caps; int cpus=(int)sysconf(_SC_NPROCESSORS_ONLN); for(int i=0;i<cpus;i++)caps+=read_file("/sys/devices/system/cpu/cpu"+std::to_string(i)+"/cpu_capacity"); for(char&q:caps)if(q=='\n')q=' '; say("processors: %d, capacity: %s",cpus,caps.c_str());
  bool first=read_file("/proc/cmdline").find("only=2")==std::string::npos,k1=true; pid_t a,b,n,r; double a0;
  // one processor for all, so that it is the shares that count
  if(first){ { cpu_set_t s; CPU_ZERO(&s); CPU_SET(0,&s); sched_setaffinity(0,sizeof s,&s); } a=busy("front","top-app"),b=busy("behind","background"),n=busy("other",nullptr),r=busy("render_service",nullptr); wait_ms(200); groups_sort(); say("render_service is in: %s",group_of(std::to_string(r)).c_str()); say("%s",groups_tell().c_str()); a0=used(a); double b0=used(b),n0=used(n),r0=used(r); wait_ms(8000); a0=used(a)-a0; b0=used(b)-b0; n0=used(n)-n0; r0=used(r)-r0; double all=a0+b0+n0+r0; say("one processor: graphics %.1f%%, in front %.1f%%, in no group %.1f%%, behind %.1f%%",r0*100/all,a0*100/all,n0*100/all,b0*100/all); k1=ok&&a0>5*n0&&r0>a0&&n0>1.3*b0&&b0>0; kill(-1,SIGKILL); while(waitpid(-1,nullptr,0)>0){} }
  // one in front, and many that HarmonyOS has put nowhere: 6 services, 12 apps, and one that writes a log; then the same after they were sorted
  if(first){ { cpu_set_t s; CPU_ZERO(&s); CPU_SET(0,&s); sched_setaffinity(0,sizeof s,&s); } a=busy("front","top-app"); std::vector<pid_t> v; for(int i=0;i<18;i++){ pid_t p=busy(i<6?"service":"app",nullptr,1,i<6?0:20010001+(uid_t)i); v.push_back(p); } b=busy("hiview",nullptr); pid_t f=busy("foundation",nullptr,0),z=busy("appspawn",nullptr,0); wait_ms(300); a0=used(a); wait_ms(5000); double before=(used(a)-a0)*20; int moved=groups_rest(),again=groups_rest(); wait_ms(300); a0=used(a); wait_ms(5000); double after=(used(a)-a0)*20;
    std::string g=group_of(std::to_string(v[0]))+" "+group_of(std::to_string(v[9]))+" "+group_of(std::to_string(b))+" "+group_of(std::to_string(f))+" "+group_of(std::to_string(z))+" me:"+group_of(std::to_string(getpid()))+" kernel:"+group_of("2"); say("one in front of 21 in no group: it gets %.0f%% of the processor, sorted (%d, then %d) %.0f%%; %s",before,moved,again,after,g.c_str()); k1&=after>before*1.4&&moved==21&&!again&&g=="dm-system dm-apps background foreground dm-start me: kernel:"; kill(-1,SIGKILL); while(waitpid(-1,nullptr,0)>0){} }
  // more to do than processors, everywhere
  { cpu_set_t s; CPU_ZERO(&s); for(int i=0;i<cpus;i++)CPU_SET(i,&s); sched_setaffinity(0,sizeof s,&s); } a=busy("front","top-app"); std::vector<pid_t> v; for(int i=0;i<cpus*3;i++)v.push_back(busy("behind","background")); wait_ms(500); a0=used(a); int on[64]={}; for(int i=0;i<50;i++){ wait_ms(100); std::string s=read_file("/proc/"+std::to_string(a)+"/stat"); size_t q=s.rfind(')'); int cpu=-1,f=2; for(size_t j=q;j<s.size();j++)if(s[j]==' '&&++f==39){ cpu=atoi(s.c_str()+j+1); break; } if(cpu>=0&&cpu<64)on[cpu]++; } a0=used(a)-a0; std::string w; for(int i=0;i<cpus;i++)w+=std::to_string(on[i])+" "; say("one in front, %d behind: it gets %.0f%% of a processor; seen on: %s",cpus*3,a0*100/5,w.c_str()); bool k2=a0>5*.75; kill(-1,SIGKILL); while(waitpid(-1,nullptr,0)>0){}
  say("groups: %s",k1&&k2?"GOOD":"BAD"); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

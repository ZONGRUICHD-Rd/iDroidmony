// Whether waiting is over sooner with ios/guest/pace.h than with time that always runs slowly, and whether work still gets the slow time. The first program of a virtual machine with ios/guest's kernel. Usage in the kernel's words: most=6
#include "../guest/pace.h"
#include <atomic>
#include <fcntl.h>
#include <linux/reboot.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <thread>
#include <time.h>
#include <unistd.h>
static std::atomic<int> slow{1}; static std::atomic<bool> with{false},work{false}; static std::atomic<int> turns{0};
static std::string text(const char*p){ std::string s; int f=open(p,O_RDONLY); char b[4096]; ssize_t n; while(f>=0&&(n=read(f,b,sizeof b))>0)s.append(b,(size_t)n); if(f>=0)close(f); return s; }
static double wall(){ uint64_t v,f; asm volatile("isb; mrs %0, cntvct_el0":"=r"(v)); asm volatile("mrs %0, cntfrq_el0":"=r"(f)); return (double)v/f; }
static double told(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec+t.tv_nsec/1e9; }
static void set(int k){ int f=open("/sys/module/slow/parameters/times",O_WRONLY); char b[8]; int n=snprintf(b,8,"%d",k); if(f<0||write(f,b,(size_t)n)<0)perror("slow"); else { slow=k; turns++; } if(f>=0)close(f); }
static const int most=6;
static void governor(){ unsigned long long b0=0,a0=0; int rest=0; for(;;){ usleep((unsigned)(start_look(slow)/slow)); unsigned long long v[8]={},all=0; sscanf(text("/proc/stat").c_str(),"cpu %llu %llu %llu %llu %llu %llu %llu %llu",v,v+1,v+2,v+3,v+4,v+5,v+6,v+7); for(auto x:v)all+=x; unsigned long long busy=all-v[3]-v[4],d=all-a0; int load=a0&&d?(int)((busy-b0)*100/d):100; b0=busy; a0=all; int k=with?start_pace(slow,most,load,rest):most; if(k!=slow)set(k); } }
int main(){ mkdir("/proc",0755); mkdir("/sys",0755); mkdir("/dev",0755); mount("p","/proc","proc",0,nullptr); mount("s","/sys","sysfs",0,nullptr); mount("d","/dev","devtmpfs",0,nullptr); int c=open("/dev/console",O_RDWR); dup2(c,0); dup2(c,1); dup2(c,2); setvbuf(stdout,nullptr,_IOLBF,0);
  set(most); std::thread(governor).detach(); for(int i=0;i<1;i++)std::thread([]{ volatile unsigned x=0; for(;;){ if(work)x=x+1; else usleep(20000); } }).detach(); bool ok=true; double waited[2]; sleep(1);
  for(int k=0;k<2;k++){ with=k; usleep(300000); double w=wall(); sleep(2); waited[k]=wall()-w; printf("waiting for 2 s takes %.1f s on the wall (%s)\n",waited[k],k?"new":"before"); }
  // one thread that calculates, right after the waiting: how long until it has the slow time, and how much of it
  double w=wall(); work=true; while(slow!=most&&wall()-w<5)usleep(5000); double until=wall()-w; double w1=wall(),t1=told(); turns=0; sleep(1); double ratio=(wall()-w1)/(told()-t1); int flips=turns; work=false; printf("work: slow again after %.2f s, then time runs at 1/%.1f, changed %d times\n",until,ratio,flips);
  ok=waited[0]>10&&waited[1]<4&&until<1&&ratio>5&&flips==0; printf("pace: %s\n",ok?"GOOD":"BAD"); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

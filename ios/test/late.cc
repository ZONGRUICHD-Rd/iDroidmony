// How late a program that draws comes to a processor while others calculate without end: in the group for graphics as groups.h has it, and with a priority of its own above all groups (urgent()). The first program of a virtual machine with ios/guest's kernel.
#include "../guest/groups.h"
#include <algorithm>
#include <dirent.h>
#include <linux/reboot.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <sys/reboot.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
void say(const char*f,...){ va_list a; va_start(a,f); vprintf(f,a); va_end(a); printf("\n"); fflush(stdout); }
std::string read_file(const std::string&p){ std::string s; int f=open(p.c_str(),O_RDONLY|O_CLOEXEC); if(f<0)return s; char b[4096]; ssize_t n; while((n=read(f,b,sizeof b))>0)s.append(b,(size_t)n); close(f); return s; }
std::vector<std::string> list_dir(const std::string&p){ std::vector<std::string> v; if(DIR*d=opendir(p.c_str())){ while(dirent*e=readdir(d))if(e->d_name[0]!='.')v.push_back(e->d_name); closedir(d); } return v; }
static double now(){ timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec*1e3+t.tv_nsec/1e6; }
static void work(double ms){ double e=now()+ms; while(now()<e); }
/** A beat every 16 ms, woken through a pipe as a thread is by another, with 3 ms of work. */
static void beats(const char*what,const char*group,bool rr){ int p[2]; if(pipe(p))return; pid_t c=fork(); if(!c){ group_put(std::string(GROUPS "/")+group+"/cgroup.procs","0"); if(rr&&!urgent(getpid()))say("no priority: %s",strerror(errno)); std::vector<double> v; double s; while(read(p[0],&s,8)==8&&s>0){ v.push_back(now()-s); work(3); } std::sort(v.begin(),v.end()); say("late: %s: %zu beats, middle %.2f ms, 95%% below %.2f, worst %.2f",what,v.size(),v[v.size()/2],v[v.size()*95/100],v.back()); _exit(0); }
  sched_param q{2}; syscall(SYS_sched_setscheduler,0,SCHED_FIFO,&q); double next=now(); for(int i=0;i<450;i++){ next+=16; timespec t={(time_t)(next/1e3),(long)((next-(double)(long)(next/1e3)*1e3)*1e6)}; clock_nanosleep(CLOCK_MONOTONIC,TIMER_ABSTIME,&t,nullptr); double s=now(); (void)!write(p[1],&s,8); } double z=0; (void)!write(p[1],&z,8); waitpid(c,nullptr,0); close(p[0]); close(p[1]); }
int main(){ for(auto d:{"/proc","/sys","/dev"})mkdir(d,0755); mount("p","/proc","proc",0,nullptr); mount("s","/sys","sysfs",0,nullptr); mount("d","/dev","devtmpfs",0,nullptr); int c=open("/dev/console",O_RDWR); dup2(c,0); dup2(c,1); dup2(c,2); std::string d=GROUPS; for(size_t i=1;(i=d.find('/',i))!=d.npos;i++)mkdir(d.substr(0,i).c_str(),0755); mkdir(d.c_str(),0755);
  if(!groups_open())say("late: no groups"); int cpus=(int)sysconf(_SC_NPROCESSORS_ONLN); std::vector<pid_t> v; for(int i=0;i<cpus*3;i++){ pid_t p=fork(); if(!p){ group_put(std::string(GROUPS "/")+(i%3?"foreground-app":"background")+"/cgroup.procs","0"); for(;;)work(i%2?1000:2),usleep(i%2?0:300); } v.push_back(p); } usleep(500000);
  for(int k=0;k<2;k++){ beats("graphics, in their group","graphic",false); beats("graphics, urgent","graphic",true); } for(pid_t p:v)kill(p,SIGKILL); while(waitpid(-1,nullptr,0)>0){} say("late: end"); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

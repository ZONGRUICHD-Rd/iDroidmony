// An app that stands still. HarmonyOS ends an app whose main thread has not come back for six seconds; here it may not (everything can take longer than on a phone, prepare.cc), so an app that waits for an answer that never comes would stay as it is for good.
// Often it is not the main thread itself that has asked: it waits for another thread of the app, and that one for the answer. Then the same is done for all of the app's threads that have not moved in the meantime and wait for an answer.
// This looks at the main thread of whoever is in front. What it waits for goes to the log after six seconds: the call, the service and what that is doing, and where in the program. After ten the call is told that it has failed, as if the service had ended: the app goes on without it.
// Included by host.cc (which also runs it as a program of its own, --frozen PID, for the one that looks has to wait for the one it looks at) and by ios/test/frozen.cc
#pragma once
#include "host.h"
#include <cxxabi.h>
#include <elf.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/ptrace.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>
static constexpr uint64_t WAITS=0x2101000000,WAITS_END=0x2104000000; // the threads in the memory the runtime shares (runtime/arena.h, OFF_TH): one that sleeps there waits for a message
/** The call into the kernel in which a thread is, and its first word; -1: it runs. */
static long in_call(int pid,int tid,uint64_t&a){ std::string s=read_file("/proc/"+std::to_string(pid)+"/task/"+std::to_string(tid)+"/syscall"); if(s.empty()||!isdigit((unsigned char)s[0]))return -1; char*e; long n=strtol(s.c_str(),&e,10); a=strtoull(e,nullptr,16); return n; }
/** How often a thread has given up its processor: the same number again, and it has not moved. */
static long long moves(int pid,int tid){ std::string s=read_file("/proc/"+std::to_string(pid)+"/task/"+std::to_string(tid)+"/status"); long long n=-1; for(auto k:{"\nvoluntary_ctxt_switches:","\nnonvoluntary_ctxt_switches:"}){ size_t i=s.find(k); if(i!=s.npos)n+=atoll(s.c_str()+i+strlen(k)); } return n; }
static std::string name_of(int pid){ std::string c=read_file("/proc/"+std::to_string(pid)+"/cmdline"); c=c.substr(0,c.find('\0')); if(c.empty()||c.find("/msh")!=c.npos){ c=read_file("/proc/"+std::to_string(pid)+"/comm"); while(!c.empty()&&c.back()=='\n')c.pop_back(); } return c; }

// ---- where a thread is ----
struct Place{ uint64_t from,to,off; std::string file; };
static std::vector<Place> places(int pid){ std::vector<Place> v; std::string s=read_file("/proc/"+std::to_string(pid)+"/maps"); for(size_t i=0;i<s.size();){ size_t e=s.find('\n',i); if(e==s.npos)e=s.size(); unsigned long long a,b,o; int k=0; std::string l=s.substr(i,e-i); i=e+1; if(sscanf(l.c_str(),"%llx-%llx %*4s %llx %*s %*s %n",&a,&b,&o,&k)>=3)v.push_back({a,b,o,k&&k<(int)l.size()?l.substr(k):""}); } return v; }
/** The function of a library, from the names it tells others: the last one that begins before. */
static std::string function_at(const std::string&file,uint64_t off){ int f=open(file.c_str(),O_RDONLY|O_CLOEXEC); if(f<0)return ""; struct stat s; std::string o; if(!fstat(f,&s)&&s.st_size>(off_t)sizeof(Elf64_Ehdr)){ size_t n=(size_t)s.st_size; auto m=(const uint8_t*)mmap(nullptr,n,PROT_READ,MAP_PRIVATE,f,0); if(m!=MAP_FAILED){ auto h=(const Elf64_Ehdr*)m; uint64_t va=~0ull;
    if(!memcmp(m,ELFMAG,4)&&h->e_ident[4]==ELFCLASS64){ if(h->e_phoff+h->e_phnum*sizeof(Elf64_Phdr)<=n)for(int i=0;i<h->e_phnum;i++){ auto&p=((const Elf64_Phdr*)(m+h->e_phoff))[i]; if(p.p_type==PT_LOAD&&off>=(p.p_offset&~4095ull)&&off<p.p_offset+p.p_filesz)va=off-p.p_offset+p.p_vaddr; }
      uint64_t best=0,size=0; const char*name=nullptr; if(va!=~0ull&&h->e_shoff+h->e_shnum*sizeof(Elf64_Shdr)<=n)for(int i=0;i<h->e_shnum;i++){ auto sh=(const Elf64_Shdr*)(m+h->e_shoff); if((sh[i].sh_type!=SHT_DYNSYM&&sh[i].sh_type!=SHT_SYMTAB)||sh[i].sh_link>=h->e_shnum||sh[i].sh_offset+sh[i].sh_size>n)continue; auto&t=sh[sh[i].sh_link]; if(t.sh_offset+t.sh_size>n)continue; auto y=(const Elf64_Sym*)(m+sh[i].sh_offset); for(size_t k=0;k<sh[i].sh_size/sizeof*y;k++)if((y[k].st_info&15)==STT_FUNC&&y[k].st_value&&y[k].st_value<=va&&y[k].st_value>best&&y[k].st_name<t.sh_size){ best=y[k].st_value; size=y[k].st_size; name=(const char*)m+t.sh_offset+y[k].st_name; } }
      if(name){ int st; char*d=abi::__cxa_demangle(name,nullptr,nullptr,&st); o=std::string(va-best<(size?size:4096)?"":"after ")+(d?d:name); free(d); if(o.size()>150)o=o.substr(0,150)+"..."; o+="+"+std::to_string(va-best); } } munmap((void*)m,n); } } close(f); return o; }
struct Regs{ uint64_t r[31],sp,pc,state; };
/** Holds a thread for a moment. Its call goes on afterwards as if nothing had been. */
static bool look(int tid,Regs&g,uint64_t&own){ if(ptrace(PTRACE_SEIZE,tid,0,0))return false; bool ok=false; int st; if(!ptrace(PTRACE_INTERRUPT,tid,0,0)&&waitpid(tid,&st,__WALL)==tid&&WIFSTOPPED(st)){ iovec v{&g,sizeof g}; ok=!ptrace(PTRACE_GETREGSET,tid,NT_PRSTATUS,&v); v={&own,8}; own=0; ptrace(PTRACE_GETREGSET,tid,0x401 /* NT_ARM_TLS */,&v); } ptrace(PTRACE_DETACH,tid,0,0); return ok; }
static void show_stack(int pid,int tid,const Regs&g){ auto m=places(pid); int f=open(("/proc/"+std::to_string(pid)+"/mem").c_str(),O_RDONLY|O_CLOEXEC); std::string c=read_file("/proc/"+std::to_string(pid)+"/task/"+std::to_string(tid)+"/comm"); while(!c.empty()&&c.back()=='\n')c.pop_back(); printf("thread %d (%s) of %s %d:\n",tid,c.c_str(),name_of(pid).c_str(),pid); uint64_t at=g.pc,fp=g.r[29],was=0; int shown=0,same=0;
  for(int i=0;i<48&&shown<26;i++){ const Place*p=nullptr; for(auto&x:m)if(at>=x.from&&at<x.to)p=&x; if(at&&at!=was){ std::string n=p?p->file:"?"; size_t k=n.rfind('/'); const bool own=n.find("/msh")!=n.npos&&n.size()-n.find("/msh")==4; if(!own){ printf("  %s+%llx %s\n",p?(k==n.npos?n.c_str():n.c_str()+k+1):"nowhere",(unsigned long long)(p?at-p->from+p->off:at),p&&!p->file.empty()?function_at(p->file,at-p->from+p->off).c_str():""); shown++; } } was=at;
    if(i==0){ at=g.r[30]; continue; } uint64_t w[2]; if(!fp||fp&7||pread(f,w,16,(off_t)fp)!=16||(w[0]&&w[0]<=fp&&++same>2))break; fp=w[0]; at=w[1]&0x7fffffffffull; /* without a signature */ } close(f); }
static std::string run_out(const std::vector<std::string>&a){ int p[2]; if(pipe(p))return ""; pid_t k=fork(); if(!k){ dup2(p[1],1); dup2(p[1],2); close(p[0]); close(p[1]); alarm(8); std::vector<char*> v; for(auto&s:a)v.push_back((char*)s.c_str()); v.push_back(nullptr); execv(v[0],v.data()); _exit(127); } close(p[1]); std::string o; char b[4096]; ssize_t r; while((r=read(p[0],b,sizeof b))>0)o.append(b,(size_t)r); close(p[0]); int st; waitpid(k,&st,0); return o; }
/** For the log: what the main thread of a program waits for. */
static int frozen_main(int pid){ setvbuf(stdout,nullptr,_IOLBF,0); uint64_t a=0; long n=in_call(pid,pid,a); printf("call %ld, %llx\n",n,(unsigned long long)a); if(n==98&&a>=WAITS&&a<WAITS_END){ char h[24]; snprintf(h,24,"%llx",(unsigned long long)a); std::string w=run_out({RT,"-w",ROOT,h}); fputs(w.c_str(),stdout);
    // the thread at the end of the chain is the one that does not answer: "by PID TP"
    size_t i=w.rfind("\nby "); int q=0; unsigned long long tp=0; if(i!=w.npos&&sscanf(w.c_str()+i+4,"%d %llx",&q,&tp)==2&&q>0)for(auto&t:list_dir("/proc/"+std::to_string(q)+"/task")){ Regs g{}; uint64_t own=0; int tid=atoi(t.c_str()); if(tid&&look(tid,g,own)&&own==tp){ uint64_t b=0; long c=in_call(q,tid,b); printf("it is in call %ld, %llx\n",c,(unsigned long long)b); show_stack(q,tid,g); break; } } }
  Regs g{}; uint64_t own; if(look(pid,g,own))show_stack(pid,pid,g); return 0; }

// ---- who stands still ----
struct Still{ std::map<int,long long> others; /* those of its threads that waited for a message, when it was seen to stand still */ long long moves=-1; uint64_t at=0; int looks=0,seen=0; bool touched=false; }; // touched: it has been held for a look, which moves it once
static std::map<int,Still> stills;
/** One look, every two seconds. `tell` gives the log lines about a program, `give_up` ends the wait at that address. */
template<class T,class G> static void frozen_look(const std::vector<int>&front,T tell,G give_up){ std::map<int,Still> now; for(int p:front){ Still s=stills.count(p)?stills[p]:Still{}; const long long m=moves(p,p); uint64_t a=0; const long n=in_call(p,p,a); s.seen++;
    // waiting for the next thing to do: epoll, poll, select; or asleep on purpose
    const bool idle=n<0||n==22||n==441||n==73||n==72||n==101||n==115; if(m<0)continue; const bool by_us=s.touched&&a==s.at&&m!=s.moves; if(by_us)s.touched=false; if(idle||(m!=s.moves&&!by_us)){ s.looks=0; s.touched=false; } else s.looks++; s.moves=m; s.at=a;
    const auto waits=[](long c,uint64_t at){ return c==98&&at>=WAITS&&at<WAITS_END; };
    if(s.looks==3){ s.others.clear(); if(!waits(n,a))for(auto&t:list_dir("/proc/"+std::to_string(p)+"/task")){ const int k=atoi(t.c_str()); uint64_t b=0; if(k&&k!=p&&waits(in_call(p,k,b),b))s.others[k]=moves(p,k); } tell(p,n); s.touched=true; }
    else if(s.looks==5){ if(waits(n,a))give_up(p,a); else for(auto&[k,was]:s.others){ uint64_t b=0; if(waits(in_call(p,k,b),b)&&moves(p,k)==was)give_up(p,b); } /* those that only wait for work are told apart by the runtime ("waits for no answer") */ }
    else if(s.looks>5&&s.looks%5==0&&!waits(n,a))s.looks=2; /* it may wait for the next one now */ if(s.seen==8)say("in front: %s %d, its main thread is in call %ld",name_of(p).c_str(),p,n); now[p]=s; } stills=now; }

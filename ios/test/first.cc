// first.cc: what becomes of a first start that was broken off (ios/guest/first.h). The first program of a virtual machine, or a program on any Linux: it works in /tmp/first
#include "first.h"
#include <stdarg.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <algorithm>
void say(const char*f,...){ va_list a; va_start(a,f); printf("test: "); vprintf(f,a); printf("\n"); fflush(stdout); va_end(a); }
// as in prepare.cc
static std::string parent(const std::string&p){ size_t i=p.rfind('/'); return i==0||i==p.npos?"/":p.substr(0,i); } bool exists(const std::string&p){ struct stat s; return !lstat(p.c_str(),&s); }
std::string read_file(const std::string&p){ std::string s; if(FILE*f=fopen(p.c_str(),"r")){ char b[512]; size_t n; while((n=fread(b,1,512,f))>0)s.append(b,n); fclose(f); } return s; }
void mkdirs(const std::string&p,mode_t m){ for(size_t i=1;i<=p.size();i++)if(i==p.size()||p[i]=='/')mkdir(p.substr(0,i).c_str(),m); }
bool write_file(const std::string&p,const std::string&s,mode_t){ mkdirs(parent(p)); FILE*f=fopen(p.c_str(),"w"); if(!f)return false; fwrite(s.data(),1,s.size(),f); return !fclose(f); }
std::vector<std::string> list_dir(const std::string&p){ std::vector<std::string> v; if(DIR*d=opendir(p.c_str())){ while(dirent*e=readdir(d))if(strcmp(e->d_name,".")&&strcmp(e->d_name,".."))v.push_back(e->d_name); closedir(d); } return v; }
void wipe(const std::string&p){ for(auto&n:list_dir(p)){ std::string q=p+"/"+n; struct stat s; if(!lstat(q.c_str(),&s)&&S_ISDIR(s.st_mode)){ wipe(q); rmdir(q.c_str()); } else unlink(q.c_str()); } }
static int bad; static void want(bool k,const char*what){ if(!k)bad++; say("%s: %s",k?"good":"WRONG",what); }
int main(){ const std::string B="/tmp/first",D=B+"/root/data",F=B+"/first",P=D+"/app/el1/bundle/public/"; auto apps=[&](int n){ for(int i=0;i<n;i++)mkdirs(P+"app"+std::to_string(i)); }; auto used=[&]{ mkdirs(D+"/service/el1"); write_file(D+"/service/el1/x","x"); }; auto anew=[&]{ wipe(B); mkdirs(B); }; auto clean=[&]{ first_clean(B,{D,B+"/up",B+"/work"}); };
  anew(); want(first_look(F,D)==FIRST_NEW,"empty data"); used(); want(first_look(F,D)==FIRST_CLEAN,"broken off before the first app"); mkdirs(B+"/up/system"); clean(); want(!exists(D)&&!exists(B+"/up")&&!exists(B+"/old")&&exists(F),"emptied, but the note stays"); used(); apps(30); want(first_look(F,D)==FIRST_ON,"broken off after 30 apps: it goes on"); apps(60); want(first_look(F,D)==FIRST_ON,"30 more: it goes on"); want(first_look(F,D)==FIRST_CLEAN,"not one more: once more with empty data"); clean(); used(); apps(99); write_file(F,"done\n"); want(first_look(F,D)==FIRST_DONE&&exists(P+"app98"),"the desktop has been there: never touched"); wipe(P); want(first_look(F,D)==FIRST_DONE,"nor if no app can be seen");
  anew(); used(); apps(99); want(first_look(F,D)==FIRST_DONE&&read_file(F)=="done\n","an earlier version's, with apps: never touched"); anew(); used(); want(first_look(F,D)==FIRST_CLEAN,"an earlier version's without a single app"); anew(); used(); write_file(P.substr(0,P.size()-1),"x"); want(first_look(F,D)==FIRST_ON,"a folder that cannot be read: not touched");
  { const std::string M=B+"/apps"; anew(); auto m=[&](bool w,First f,int n,int all){ return more_look(M,w,f,n,all); };
    want(!m(false,FIRST_DONE,108,219)&&!exists(M),"only some apps wanted: nothing is done"); want(!m(true,FIRST_NEW,0,219)&&!m(true,FIRST_ON,30,219)&&!exists(M),"the first start installs by itself"); want(!m(true,FIRST_DONE,-1,219)&&!m(true,FIRST_DONE,108,0)&&!exists(M),"unknown numbers: nothing is done");
    want(m(true,FIRST_DONE,108,219),"all wanted later: the missing ones are added"); want(m(true,FIRST_DONE,150,219),"broken off: once more"); want(!m(true,FIRST_DONE,150,219),"but not for ever"); write_file(M,"all\n"); want(!m(true,FIRST_DONE,200,219),"done once: never again"); anew(); want(!m(true,FIRST_DONE,220,219)&&read_file(M)=="all\n","all there already"); }
  { const std::string M=B+"/apps"; anew(); auto l=[&](bool w,First f){ return less_look(M,w,f); }; want(!l(false,FIRST_DONE)&&!exists(M),"nothing is to go: nothing is done"); want(!l(true,FIRST_NEW)&&!exists(M),"nothing goes at the first start"); write_file(M,"all\n"); want(!l(false,FIRST_DONE)&&read_file(M)=="all\n","what is known stays");
    want(l(true,FIRST_DONE),"the additional ones are to go"); want(l(true,FIRST_DONE),"broken off: once more"); want(!l(true,FIRST_DONE),"but not for ever"); want(!l(false,FIRST_DONE)&&!exists(M),"no longer asked for: forgotten"); want(l(true,FIRST_DONE),"asked for again: tried again"); write_file(M,"few\n"); want(more_look(M,true,FIRST_DONE,108,219),"all wanted once more: they come back"); }
  { Watch w; uint64_t t=1000; int n=0; bool s=false; for(int i=0;i<600;i++,t+=2000){ if(i%30==0)n++; w.look(t,n,150,90); s|=w.stuck(); } want(!s,"an app a minute, busy: no hang"); }
  { Watch w; uint64_t t=1000; int at=0; for(int i=0;i<600&&!at;i++,t+=2000){ w.look(t,0,i<20?i*5:100,i<30?90:3); if(w.stuck())at=(int)(w.t/1000); } want(at>200&&at<260,"nobody works any more: seen after some minutes"); say("after %d s",at); }
  { Watch w; uint64_t t=1000; int at=0; for(int i=0;i<900&&!at;i++,t+=2000){ w.look(t,0,120,100); if(w.stuck())at=(int)(w.t/1000); } want(at>=900&&at<910,"busy, but not one app in 15 minutes"); }
  { Watch w; w.look(1000,5,100,90); w.look(1000+3600000,5,100,1); want(!w.stuck()&&w.t==30000,"an hour in the background does not count"); }
  say(bad?"%d WRONG":"all good",bad); if(getpid()==1){ sync(); usleep(300000); reboot(RB_POWER_OFF); } return bad!=0; }

// The first start of HarmonyOS, which installs its apps. If it is broken off (the user closes the app, iOS ends it, or it hangs), what it leaves behind may be so incomplete that no later start gets any further:
// "0 of about 99 apps installed" for ever. Nobody has used that HarmonyOS yet, so nothing is lost if it begins with empty data once more. Tested by ios/test/first.cc.
//   FILE holds "begun N" (N: how many apps there were when the latest try began) until the desktop has been there once, then "done".
#pragma once
#include "host.h"
#include <dirent.h>
/** How many apps are installed; -1 if that cannot be read. */
static int first_apps(const std::string&data){ DIR*d=opendir((data+"/app/el1/bundle/public").c_str()); if(!d)return errno==ENOENT?0:-1; int n=0; errno=0; while(dirent*e=readdir(d))n+=e->d_name[0]!='.'; if(errno)n=-1; closedir(d); return n; }
enum First{ FIRST_NEW, FIRST_ON, FIRST_CLEAN, FIRST_DONE };
/** Before every start. FIRST_CLEAN: it has got nowhere, the data has to be emptied. What an earlier version of the app has made is only that if not one app is in it. */
static First first_look(const std::string&file,const std::string&data){ std::string s=read_file(file); int n=first_apps(data),was=0; if(s.rfind("done",0)==0)return FIRST_DONE; bool begun=sscanf(s.c_str(),"begun %d",&was)==1; if(n<0)return FIRST_ON;
  if(!begun&&n>0){ write_file(file,"done\n"); return FIRST_DONE; } bool used=begun||exists(data+"/service"); First r=!used?FIRST_NEW:n==0||n<=was?FIRST_CLEAN:FIRST_ON; write_file(file,"begun "+std::to_string(r==FIRST_ON?n:0)+"\n"); return r; }
/** HarmonyOS reads its list of apps only at the first start, and again after an update of the system: whether it is to believe in one (persist.bms.test-upgrade), so that it installs what is new in the list and removes what is no longer in it, with its data. What the user has installed is in no list and stays.
    FILE: "is LIST" once a start with this list of chosen apps has come to the desktop; "try N LIST" before that, twice at most; "first LIST" during the first start, which installs by itself; "mixed": the choice was another one when the first start was broken off. "all" and "few" are from earlier versions, which had only a switch. `whole`: every app is chosen. */
static bool pick_look(const std::string&file,const std::string&list,bool whole,First first){ const std::string s=read_file(file); if(first!=FIRST_DONE){ write_file(file,first!=FIRST_ON||s=="first "+list?"first "+list:"mixed"); return false; } if(s=="is "+list)return false; if(s=="first "+list||(whole&&s=="all\n")){ write_file(file,"is "+list); return false; }
  int k=0,at=0; if(sscanf(s.c_str(),"try %d %n",&k,&at)!=1||at<=0||s.substr((size_t)at)!=list)k=0; if(k>=2)return false; write_file(file,"try "+std::to_string(k+1)+" "+list); return true; }
/** The desktop is there. True: HarmonyOS has the chosen apps. */
static bool pick_done(const std::string&file,const std::string&list,bool looked){ const std::string s=read_file(file); if(looked||s=="first "+list)write_file(file,"is "+list); else if(s!="is "+list){ if(s=="mixed")unlink(file.c_str()); return false; } return true; }
/** Emptied by another name first: if this is broken off, too, nobody takes the half for the whole. */
static void first_clean(const std::string&base,const std::vector<std::string>&what){ int k=0; std::string old=base+"/old"; wipe(old); mkdirs(old); for(auto&w:what)if(exists(w)&&rename(w.c_str(),(old+"/"+std::to_string(k++)).c_str()))say("%s: %s",w.c_str(),strerror(errno)); wipe(old); rmdir(old.c_str()); }
/** Whether a start still gets on, by a clock that does not count while iOS lets the app sleep. */
struct Watch{ uint64_t t=0,news=0,idle=0,at=0; int apps=0,most=0;
  /** now: ms on the wall's clock; n apps; p programs; busy: % of the processors. */
  void look(uint64_t now,int n,int p,int busy){ uint64_t d=at?now-at:0; at=now; t+=d>30000?30000:d; if(n>apps||p>most+2){ apps=n>apps?n:apps; most=p>most?p:most; news=t; } if(busy>=15)idle=t; }
  /** It hangs: nothing new and nobody works, or nothing new for so long that even a slow phone would have got on. */
  bool stuck()const{ uint64_t q=t-news; return (q>180000&&t-idle>120000)||(!apps&&t>900000&&q>300000)||q>900000; } };

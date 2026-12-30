// The secrets of the machine's security chip, which is software (chip/) and reads them from /dev/msh_tee/<service>/. On Android Chip.kt makes them with the container; here they are made at the first start that has none.
// The root key and the key of the authentication tokens are drawn here and never leave the machine. The keys of the attestation and their certificates are made by the app (Chip.swift): asked with "chip?", it answers "Q NAME BASE64" for each and "Q." after the last.
// They lie on the data disk beside HarmonyOS' data and are never replaced: with another root key nothing that HarmonyOS has locked away could be opened.
#pragma once
#include <sys/random.h>
#include <sys/stat.h>
#define CHIP ROOT "/dev/msh_tee"
static const char*const CHIP_PARTS[]={"root.der","ca.der","device.der","device.key","anon_root.der","anon_ca.der","anon_ca.key","anon_dev.der","anon_dev.key"};
/** Whole or not at all, also if the machine is switched off meanwhile. */
static bool chip_keep(const std::string&p,const std::string&d){ std::string t=p+".new"; int f=open(t.c_str(),O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC,0600); if(f<0)return false; bool ok=write(f,d.data(),d.size())==(ssize_t)d.size()&&!fsync(f); close(f); return ok&&!rename(t.c_str(),p.c_str()); }
static std::string chip_random(size_t n){ std::string s(n,0); size_t i=0; while(i<n){ ssize_t r=getrandom(&s[i],n-i,0); if(r>0)i+=(size_t)r; else if(errno!=EINTR)return ""; } return s; }
/** The keys that are nothing but chance. */
static bool chip_keys(){ for(auto d:{"huks","user_auth","pin_auth"})mkdirs(std::string(CHIP "/")+d,0700); bool ok=true; auto have=[&](const char*p,size_t n){ std::string s=read_file(p); if(s.size()==n)return s; s=chip_random(n); if(s.size()!=n||!chip_keep(p,s)){ ok=false; return std::string(); } say("the security chip has a new key: %s",strrchr(p,'/')+1); return s; };
  have(CHIP "/huks/root",32); std::string t=have(CHIP "/huks/token",64); if(ok&&read_file(CHIP "/user_auth/token")!=t)ok=chip_keep(CHIP "/user_auth/token",t); return ok; }
static bool chip_whole(){ return exists(CHIP "/huks/made"); }
static std::string chip_bytes(const std::string&s){ std::string o; uint32_t v=0; int n=0; for(char c:s){ int d=c>='A'&&c<='Z'?c-'A':c>='a'&&c<='z'?c-'a'+26:c>='0'&&c<='9'?c-'0'+52:c=='+'?62:c=='/'?63:-1; if(d<0)break; v=v<<6|(uint32_t)d; if(++n==4){ o+=(char)(v>>16); o+=(char)(v>>8); o+=(char)v; n=0; v=0; } } if(n==3){ o+=(char)(v>>10); o+=(char)(v>>2); } else if(n==2)o+=(char)(v>>4); return o; }
/** A line of the app's answer. All nine belong together: kept only when the last has come. */
static void chip_order(const std::string&l){ static std::map<std::string,std::string> got; if(l!="Q."){ size_t i=l.find(' ',2); if(l.size()>2&&i!=l.npos)got[l.substr(2,i-2)]=chip_bytes(l.substr(i+1)); return; }
  bool ok=!chip_whole(); for(auto n:CHIP_PARTS){ auto&d=got[n]; if(d.size()<64||d.size()>4096||d[0]!=0x30)ok=false; } for(auto n:CHIP_PARTS)if(ok)ok=chip_keep(std::string(CHIP "/huks/")+n,got[n]); if(ok)ok=chip_keep(CHIP "/huks/made","1\n"); got.clear(); say(ok?"the security chip has its certificates":chip_whole()?"the security chip has certificates already":"the certificates of the security chip did not arrive whole"); }

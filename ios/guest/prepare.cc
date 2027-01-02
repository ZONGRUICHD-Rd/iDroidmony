// Makes a HarmonyOS out of the firmware's own images, inside the virtual machine. On Android the images are taken apart once and the files changed in place (Firmware.kt, Main.java); here the images are
// mounted as they are and Droidmony's changes lie over them (overlayfs), in this order from the top:
//   up/PART      what HarmonyOS itself has written
//   gen/PART     files of the firmware with Droidmony's changes, made anew at every start (this file)
//   /new/files/PART  Droidmony's own files as they are in this repository (ios/guest/files.sh), in the machine's first file system; left out where HarmonyOS did not get to its desktop with them
//   /g/files/PART  those of the release that the app is made from (tools/stage.sh)
//   /fw/PART     the firmware
// The changes themselves are those of Firmware.kt and Main.java; `host --adjust` lets tests/adjust.sh compare them with what Firmware.kt makes.
#include "host.h"
#include "phone.h"
#include "apps.h"
#include <algorithm>
#include <array>
#include <dirent.h>
#include <map>
#include <set>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/xattr.h>

std::string read_file(const std::string&p){ std::string s; int f=open(p.c_str(),O_RDONLY|O_CLOEXEC); if(f<0)return s; char b[65536]; ssize_t n; while((n=read(f,b,sizeof b))>0)s.append(b,(size_t)n); close(f); return s; }
bool exists(const std::string&p){ struct stat s; return !lstat(p.c_str(),&s); }
bool is_dir(const std::string&p){ struct stat s; return !stat(p.c_str(),&s)&&S_ISDIR(s.st_mode); }
void mkdirs(const std::string&p,mode_t m){ for(size_t i=1;i<=p.size();i++)if(i==p.size()||p[i]=='/')mkdir(p.substr(0,i).c_str(),m); }
static std::string parent(const std::string&p){ return p.substr(0,p.rfind('/')); }
/** Whole or not at all. */
bool write_file(const std::string&p,const std::string&s,mode_t m){ mkdirs(parent(p)); std::string t=p+".new"; int f=open(t.c_str(),O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC,m); if(f<0)return false; size_t k=0; while(k<s.size()){ ssize_t n=write(f,s.data()+k,s.size()-k); if(n<=0)break; k+=(size_t)n; } fchmod(f,m); close(f); return k==s.size()&&!rename(t.c_str(),p.c_str()); }
/** In its place: for files that a program of HarmonyOS keeps open. */
void write_over(const std::string&p,const std::string&s){ mkdirs(parent(p)); int f=open(p.c_str(),O_WRONLY|O_CREAT|O_CLOEXEC,0644); if(f<0)return; if(write(f,s.data(),s.size())>=0)(void)!ftruncate(f,(off_t)s.size()); close(f); }
std::vector<std::string> list_dir(const std::string&p){ std::vector<std::string> v; if(DIR*d=opendir(p.c_str())){ while(dirent*e=readdir(d))if(strcmp(e->d_name,".")&&strcmp(e->d_name,".."))v.push_back(e->d_name); closedir(d); } std::sort(v.begin(),v.end()); return v; }
void wipe(const std::string&p){ for(auto&n:list_dir(p)){ std::string q=p+"/"+n; struct stat s; if(!lstat(q.c_str(),&s)&&S_ISDIR(s.st_mode)){ wipe(q); rmdir(q.c_str()); } else unlink(q.c_str()); } }
static void link_to(const std::string&at,const std::string&to){ unlink(at.c_str()); if(symlink(to.c_str(),at.c_str()))say("link %s: %s",at.c_str(),strerror(errno)); }

static std::string replace_all(std::string s,const std::string&a,const std::string&b){ for(size_t i=0;(i=s.find(a,i))!=s.npos;i+=b.size())s.replace(i,a.size(),b); return s; }
/** What stands between `a` and `b`, the first time, becomes `v`. */
static std::string between(std::string s,const std::string&a,const std::string&b,const std::string&v){ size_t i=s.find(a); if(i==s.npos)return s; i+=a.size(); size_t j=s.find(b,i); return j==s.npos?s:s.replace(i,j-i,v); }

// ---- the C library ---- see Firmware.library: every system call whose answer has to be the runtime's becomes a jump to a stub
template<class T> static T at(const std::string&d,size_t o){ T v; memcpy(&v,d.data()+o,sizeof v); return v; }
std::string adjust_library(std::string&d,uint64_t entry,const std::set<int>&ours){
  struct Seg{ uint32_t type,flags; uint64_t o,va,fs,ms; }; std::vector<Seg> ph; if(d.size()<64||at<uint32_t>(d,0)!=0x464c457f)return "";
  uint64_t off=at<uint64_t>(d,32),end=0; int n=at<uint16_t>(d,56); for(int i=0;i<n;i++){ size_t p=off+56*(size_t)i; ph.push_back({at<uint32_t>(d,p),at<uint32_t>(d,p+4),at<uint64_t>(d,p+8),at<uint64_t>(d,p+16),at<uint64_t>(d,p+32),at<uint64_t>(d,p+40)}); if(ph.back().type==1)end=std::max(end,ph.back().va+ph.back().ms); }
  end=(end+4095)&~4095ull; std::string s; auto w=[&](std::initializer_list<uint32_t> l){ for(uint32_t x:l)s.append((char*)&x,4); }; auto jump=[](uint32_t op,int64_t dist){ return op|((uint32_t)(dist>>2)&0x3ffffff); }; auto set=[&](size_t o,uint32_t v){ memcpy(&d[o],&v,4); };
  s.append((char*)&entry,8); w({0xa9bf47f0,0x58000010|((uint32_t)(-3&0x7ffff)<<5),0xd61f0200,0xd503201f});
  for(auto&p:ph){ if(p.type!=1||!(p.flags&1))continue; for(int64_t i=0;i<(int64_t)(p.fs/4);i++){ size_t o=p.o+4*(size_t)i; if(at<uint32_t>(d,o)!=0xd4000001)continue; int nr=-1;
      for(int k=1;k<=23&&i>=k;k++){ uint32_t y=at<uint32_t>(d,o-4*(size_t)k),m=y&0xffe0001f; if(m==0xd2800008||m==0x52800008){ nr=y>>5&0xffff; break; } uint32_t h=y>>24&0x7f; if((y&31)==8&&(h==0x2a||h==0x11||h==0x0b))break; }
      int64_t a=(int64_t)s.size(),site=(int64_t)p.va+4*i,st=(int64_t)end+a;
      if(nr==220&&i>=5&&at<uint32_t>(d,o-20)==0xd3407c40){ w({0x52800010,0x72a00010|0x7e02u<<5,0x8a300000,0xd4000001,jump(0x14000000,site+4-(st+16)),0xd503201f}); set(o,jump(0x14000000,st-site)); continue; }
      if(nr>=0&&!ours.count(nr))continue; w({0xa9bf7bfd,jump(0x94000000,8-(a+4)),0xa8c17bfd,jump(0x14000000,site+4-(st+12))}); set(o,jump(0x14000000,st-site)); } }
  return s; }

// ---- texts ----
/** Takes out the kinds of sound stream that Droidmony's sound driver does not make (Firmware.sound). */
std::string adjust_sound(const std::string&s){ size_t a=s.find("<adapter name=\"primary\""); if(a==s.npos)return s; size_t e=s.find("</adapter>",a); if(e==s.npos)return s; e+=10; std::string p=s.substr(a,e-a); std::set<std::string> gone;
  for(size_t i=0;(i=p.find("<pipe name=\"",i))!=p.npos;){ size_t q=p.find('"',i+12),z=p.find("</pipe>",i); if(q==p.npos||z==p.npos)break; z+=7; std::string body=p.substr(i,z-i); bool out=false; for(auto f:{"FLAG_FAST","FLAG_LOWPOWER","FLAG_VOIP"})out|=body.find(f)!=body.npos; if(!out){ i=z; continue; } gone.insert(p.substr(i+12,q-i-12)); while(i&&strchr(" \t\r\n",p[i-1]))i--; p.erase(i,z-i); }
  for(size_t i=0;(i=p.find("supportPipes=\"",i))!=p.npos;){ i+=14; size_t q=p.find('"',i); if(q==p.npos)break; std::string l=p.substr(i,q-i)+",",o; for(size_t k=0,m;(m=l.find(',',k))!=l.npos;k=m+1){ std::string x=l.substr(k,m-k),t=x; while(!t.empty()&&t[0]==' ')t.erase(0,1); while(!t.empty()&&t.back()==' ')t.pop_back(); if(!gone.count(t))o+=(o.empty()?"":",")+x; } p.replace(i,q-i,o); i+=o.size(); }
  return s.substr(0,a)+p+s.substr(e); }

/** The pieces "{...}" or values of the array that begins at `i` ('['), as [from, to); strings are respected. */
static std::vector<std::pair<size_t,size_t>> pieces(const std::string&s,size_t i,size_t&end){ std::vector<std::pair<size_t,size_t>> v; int deep=0; size_t from=i+1; for(size_t k=i;k<s.size();k++){ char c=s[k]; if(c=='"'){ for(k++;k<s.size()&&s[k]!='"';k++)if(s[k]=='\\')k++; continue; } if(c=='{'||c=='[')deep++; else if(c=='}'||c==']'){ if(--deep==0){ if(s.find_first_not_of(" \t\r\n",from)<k)v.push_back({from,k}); end=k; return v; } } else if(c==','&&deep==1){ v.push_back({from,k}); from=k+1; } } end=s.npos; return v; }
static size_t array_of(const std::string&s,const char*key,size_t from=0){ size_t i=s.find(std::string("\"")+key+"\"",from); if(i==s.npos)return i; i=s.find_first_not_of(" \t\r\n:",i+strlen(key)+2); return i!=s.npos&&s[i]=='['?i:s.npos; }
/** Services that name only the driver host, without number and name, would be read before Droidmony's own entry: out (Firmware.bare). */
std::string adjust_bare(const std::string&s){ size_t a=array_of(s,"services"),e; if(a==s.npos)return s; auto v=pieces(s,a,e); if(e==s.npos)return s; std::string o; bool changed=false; for(auto&[f,t]:v){ std::string x=s.substr(f,t-f); size_t p=array_of(x,"path"),q; if(p!=x.npos){ auto w=pieces(x,p,q); if(w.size()==1){ std::string y=x.substr(w[0].first,w[0].second-w[0].first); size_t k=y.rfind("/hdf_devhost\""); if(k!=y.npos&&y.find_first_not_of(" \t\r\n",k+13)==y.npos){ changed=true; continue; } } } o+=(o.empty()?"":",")+x; } return changed?s.substr(0,a+1)+o+s.substr(e):s; }

int careful;
/** Whether Droidmony's newer runtime and drivers are used (/new). */
static bool fresh;
static Chosen chosen;
/** The HarmonyOS of a computer (HUAWEI's MateBook), by the firmware's own words (Firmware.kind): it has a desktop with windows, lies on its side, and never turns. */
static bool pc;
/** The entries of the list of apps: `take` gets the name of each one's folder and what kind it is, and says whether it stays. */
static std::string sift(const std::string&s,const std::function<bool(const std::string&,Kind)>&take){ size_t a=array_of(s,"install_list"),e; if(a==s.npos)return s; auto v=pieces(s,a,e); if(e==s.npos)return s; std::string o; for(auto&[f,t]:v){ std::string x=s.substr(f,t-f); size_t i=x.find("\"app_dir\""); if(i!=x.npos)i=x.find('"',x.find(':',i)); size_t j=i==x.npos?i:x.find('"',i+1); if(j!=x.npos){ std::string n=x.substr(i+1,j-i-1); n=n.substr(n.rfind('/')+1); size_t r=x.find("\"removable\""); if(!take(n,app_kind(n,r!=x.npos&&x.find("true",r)!=x.npos)))continue; } o+=(o.empty()?"":",")+x; } return s.substr(0,a+1)+o+s.substr(e); }
/** The first start installs every app of the list, which takes the emulated processor very long: without those the user does not want (apps.h). */
std::string adjust_apps(const std::string&s){ return sift(s,[](const std::string&n,Kind k){ return chosen.has(n,k,fresh); }); }

static std::string para(const std::string&text,const std::string&key){ for(size_t i=0;i<text.size();){ size_t e=text.find('\n',i); if(e==text.npos)e=text.size(); std::string l=text.substr(i,e-i); i=e+1; size_t q=l.find('='); if(q==l.npos)continue; auto trim=[](std::string x){ while(!x.empty()&&isspace((unsigned char)x[0]))x.erase(0,1); while(!x.empty()&&isspace((unsigned char)x.back()))x.pop_back(); return x; }; if(trim(l.substr(0,q))==key)return trim(l.substr(q+1)); } return ""; }

const char*runtime(){ return fresh?"/new/msh":"/g/msh"; } static std::string own(const std::string&p){ return (fresh?"/new/files/":"/g/files/")+p; }
// ---- the layers ----
static const char*const PARTS[]={"system","chip_prod","sys_prod","vendor","cust"};
/** The firmware's own text of a file: Droidmony's files hide some of them, so it is taken from below. `system.img` holds the whole root, the others their folder. */
static std::string fw(const std::string&p){ return p.rfind("system/",0)==0?"/fw/system/"+p:"/fw/"+p; }
static std::string gen(const std::string&p){ return BASE "/gen/"+p; }
static void amend(const std::string&p,const std::function<std::string(const std::string&)>&f){ if(!exists(fw(p)))return; std::string a=read_file(fw(p)),b=f(a); struct stat s; mode_t m=stat(fw(p).c_str(),&s)?0644:s.st_mode&0777; if(a!=b&&!write_file(gen(p),b,m))say("%s: %s",p.c_str(),strerror(errno)); }
static const char*const LISTS[]={"system/etc/app/install_list.json","sys_prod/etc/app/install_list.json","sys_prod/variant/region_comm/china/etc/app/install_list.json"};
/** What the user has chosen; the app is told which apps of this firmware there are to choose from. The last answer is kept in case the app gives none. */
Picked pick_apps(const Conf&c){ Picked p; const std::string kept=BASE "/chosen"; std::string t; if(c.get("apps")!="some")t=""; else if(phone_ask(PH_APPS,nullptr,0,t,8000)&&!t.empty()){ if(read_file(kept)!=t)write_file(kept,t); } else { t=read_file(kept); say("the app does not say which apps it wants: %s",t.empty()?"the usual ones":"as last time"); } chosen.read(t); p.on=chosen.on; p.whole=true; std::set<std::string> in; std::map<std::string,Kind> all;
  for(auto l:LISTS)sift(read_file(fw(l)),[&](const std::string&n,Kind k){ if(k==APP_ALWAYS)p.always++; else all[n]=k; return true; }); for(auto&[n,k]:all){ p.offer+=(p.offer.empty()?"":" ")+n+(k==APP_USUAL?":1":":2"); if(chosen.has(n,k,true)){ in.insert(n); p.list+=(p.list.empty()?"":",")+n; } else p.whole=false; } if(all.empty())p.on=false; p.many=(int)in.size(); p.of=(int)all.size(); return p; }
/** HarmonyOS' boot film: one of the firmware's own files, a film or a ZIP of pictures, which the app plays with the phone's means (Film.swift). In the machine each picture is unpacked by translated code, and there are ten in a second. "" if there is none. */
#define FILM_TEXT "sys_prod/etc/bootanimation/bootanimation_custom_config.json"
static bool film_good(const std::string&p){ struct stat s; size_t n=p.size(); return n>4&&(p.substr(n-4)==".mp4"||p.substr(n-4)==".zip")&&!stat(p.c_str(),&s)&&S_ISREG(s.st_mode)&&s.st_size>1000&&s.st_size<(96<<20); }
std::string film_file(){ std::string s=read_file(fw(FILM_TEXT)); auto value=[&](const char*k)->std::string{ size_t i=s.find(std::string("\"")+k+"\""); if(i==s.npos)return ""; i=s.find_first_not_of(" \t\r\n:",i+strlen(k)+2); if(i==s.npos||s[i]!='"')return ""; size_t e=s.find('"',i+1); return e==s.npos?"":s.substr(i+1,e-i-1); };
  for(auto k:{"cust.bootanimation.video_default","cust.bootanimation.video","cust.bootanimation.pics"}){ std::string v=value(k); if(v.size()<2||v[0]!='/')continue; v=fw(v.substr(1)); if(film_good(v))return v; } for(auto p:{"system/etc/graphic/bootvideo.mp4","system/etc/graphic/bootpic.zip"})if(film_good(fw(p)))return fw(p); return ""; }
/** The name by which the app knows whether it has this one already. */
std::string film_name(const std::string&p){ struct stat s; if(stat(p.c_str(),&s))return ""; uint64_t h=14695981039346656037ull; for(char c:p+" "+std::to_string(s.st_size)+" "+std::to_string(s.st_mtime))h=(h^(uint8_t)c)*1099511628211ull; char b[20]; snprintf(b,20,"%016llx",(unsigned long long)h); return b; }
/** What the firmware says it is for: "phone", "tablet", or "2in1" for a computer. */
std::string device_type(){ for(auto d:{"sys_prod/etc/param","system/etc/param","vendor/etc/param","chip_prod/etc/param"})for(auto&f:list_dir(fw(d)))if(f.size()>5&&f.substr(f.size()-5)==".para"){ std::string v=para(read_file(fw(std::string(d)+"/"+f)),"const.product.devicetype"); if(v.size()>1&&v[0]=='"')v=v.substr(1,v.size()-2); if(v=="2in1"||v=="phone"||v=="tablet")return v; } return ""; }
/** Hides what the firmware has in this folder. */
static void empty_dir(const std::string&p){ mkdirs(gen(p)); if(setxattr(gen(p).c_str(),"trusted.overlay.opaque","y",1,0))say("opaque %s: %s",p.c_str(),strerror(errno)); }

/** The firmware is for several models, each with a folder of its own settings: the one the user has named, else the first (Identity.variant). */
static std::string variant(const Conf&c){ std::vector<std::string> v; for(auto&n:list_dir("/fw/sys_prod/variant/hw_oem"))if(n!="factory"&&exists("/fw/sys_prod/variant/hw_oem/"+n+"/etc/param/hw_defaults.para"))v.push_back(n); for(auto&n:v)if(n==c.get("device.model"))return n; return v.empty()?"":v[0]; }

static void library(){ std::string p="system/lib/ld-musl-aarch64.so.1",d=read_file(fw(p)); std::set<int> ours; std::string c=read_file(own("numbers/calls")); for(size_t i=0;(i=c.find("X(",i))!=c.npos;i+=2)if(isdigit((unsigned char)c[i+2]))ours.insert(atoi(c.c_str()+i+2));
  uint64_t entry=strtoull(read_file(own("numbers/entry")).c_str(),nullptr,16); std::string s=adjust_library(d,entry,ours); if(s.empty()||ours.empty()||!entry){ say("the C library could not be changed"); return; } write_file(gen(p+".stubs"),s,0644); write_file(gen(p),d,0755); }

/** The words of an array of texts. */
static std::vector<std::string> words(const std::string&s,size_t i){ std::vector<std::string> v; size_t e; for(auto&[f,t]:pieces(s,i,e)){ std::string x=s.substr(f,t-f); size_t a=x.find('"'),b=x.rfind('"'); if(a!=x.npos&&b>a)v.push_back(x.substr(a+1,b-a-1)); } return v; }
static std::string value(const std::string&s,const char*k){ size_t i=s.find(std::string("\"")+k+"\""); if(i==s.npos)return ""; i=s.find('"',s.find(':',i)); size_t e=i==s.npos?i:s.find('"',i+1); return e==s.npos?"":s.substr(i+1,e-i-1); }
/** The driver hosts have other numbers in every firmware (Firmware.hosts). One the firmware does not have is left out: its number is another host's there, and it would pass for that one. Only program, number and name are taken over. */
std::string adjust_hosts(const std::string&ours,const std::vector<std::string>&theirs,bool usb){ std::map<std::string,std::vector<std::string>> fw; std::string more; for(auto&t:theirs){ size_t a=array_of(t,"services"),e; if(a==t.npos)continue; for(auto&[f,z]:pieces(t,a,e)){ std::string x=t.substr(f,z-f),n=value(x,"name"); size_t p=array_of(x,"path"); if(n.empty()||p==x.npos)continue; auto w=words(x,p); if(w.size()>=5){ w.resize(5); fw[n]=w; if(usb&&n=="usb_host")more=x; } } }
  if(fw.empty())return ours; size_t a=array_of(ours,"services"),e; if(a==ours.npos)return ours; std::string o; for(auto&[f,z]:pieces(ours,a,e)){ std::string x=ours.substr(f,z-f); size_t p=array_of(x,"path"),q; if(p!=x.npos){ auto w=words(x,p); if(!w.empty()&&w[0].size()>12&&w[0].substr(w[0].size()-12)=="/hdf_devhost"){ auto i=fw.find(value(x,"name")); if(i==fw.end())continue; pieces(x,p,q); std::string l="["; for(auto&k:i->second)l+=(l.size()>1?",\"":"\"")+k+"\""; x=x.substr(0,p)+l+x.substr(q); } } o+=(o.empty()?"":",")+x; } if(!more.empty())o+=(o.empty()?"":",")+more; return ours.substr(0,a+1)+o+ours.substr(e); }
static void hosts(){ const std::string p="vendor/etc/init.msh.cfg"; std::string a=read_file(own(p)); if(a.empty())return; std::vector<std::string> l={read_file("/fw/chip_prod/etc/init/hdf_devhost.cfg")}; size_t i=array_of(l[0],"import"); if(i!=std::string::npos)for(auto&f:words(l[0],i))if(f.size()>1&&f[0]=='/'&&f.find("..")==f.npos)l.push_back(read_file(fw(f.substr(1)))); std::string b=adjust_hosts(a,l,pc); if(a!=b){ write_file(gen(p),b,0644); say("the driver hosts have the firmware's numbers"); } }
static std::string quoted(const std::string&s){ std::string o="\""; for(char c:s){ if(c=='\n')o+="\\n"; else { if(c=='"'||c=='\\')o+='\\'; o+=c; } } return o+"\""; }
/** Whom HarmonyOS is to trust besides those of the firmware (Signer.trust, trustRoots): the app's own key, with which it signs packages that nobody has signed, and certificates the user has added. From the app: blocks "sign|ca NAME", then the certificate, then an empty line. HarmonyOS' check itself stays as it is. */
std::string adjust_roots(std::string s,const std::string&name,const std::string&pem){ if(s.find(quoted(name))!=s.npos)return s; size_t i=s.find('{'); if(i==s.npos)return s; bool more=s.find_first_not_of(" \t\r\n",i+1)!=s.find('}',i); return s.insert(i+1,"\n"+quoted(name)+":"+quoted(pem)+(more?",":"")); }
std::string adjust_sources(std::string s,const std::string&root,const std::string&leaf){ size_t a=array_of(s,"trust-app-source"),e; if(a==s.npos||s.find("\"droidmony sideload\"")!=s.npos)return s; auto v=pieces(s,a,e); if(e==s.npos)return s; std::string l=quoted(leaf),r=quoted(root); return s.insert(e,std::string(v.empty()?"":",")+"{\"name\":\"droidmony sideload\",\"app-signing-cert\":"+l+",\"profile-signing-certificate\":"+l+",\"profile-debug-signing-certificate\":"+l+",\"issuer-ca\":"+r+",\"root-ca\":"+r+",\"max-certs-path\":2,\"critialcal-cert-extension\":[\"keyusage\"]}"); }
static void trust(){ std::string t; if(!phone_ask(PH_LAND,nullptr,0,t,8000)||t.empty()){ say("the app names nobody to trust"); return; } const std::string d="system/etc/security/"; std::vector<std::array<std::string,3>> l; for(size_t i=0;i<t.size();){ size_t e=t.find("\n\n",i); if(e==t.npos)e=t.size(); std::string b=t.substr(i,e-i); i=e+2; size_t n=b.find('\n'),k=b.find(' '); if(n==b.npos||k>n)continue; l.push_back({b.substr(0,k),b.substr(k+1,n-k-1),b.substr(n+1)+"\n"}); }
  amend(d+"trusted_root_ca.json",[&](std::string s){ for(auto&x:l)s=adjust_roots(s,x[1],x[2]); return s; }); for(auto&x:l)if(x[0]=="sign"){ std::string root=x[1],leaf=root; size_t i=leaf.rfind("CN="); leaf=leaf.substr(0,i+3)+"Droidmony Sideload Application"; amend(d+"trusted_apps_sources.json",[&](std::string s){ return adjust_sources(s,root,leaf); }); } say("%zu more certificates are trusted",l.size()); }
/** The window managers hear from Droidmony's own library how the phone is held (drivers/display/motion.cc). The name has the same length. */
static void rotation(){ const std::string sdk="system/lib64/platformsdk/",from=std::string("/")+sdk+"libmotion_agent.z.so"+'\0',to=std::string("/")+sdk+"libmsh_rotation.z.so"+'\0'; if(!exists(own(sdk+"libmsh_rotation.z.so")))return; for(auto&p:{sdk+"libscreen_session_manager.z.so",sdk+"libscene_session_manager.z.so",std::string("system/lib64/libdms.z.so")})amend(p,[&](std::string s){ size_t i=s.find(from); return i==s.npos?s:s.replace(i,to.size(),to); }); }

static void texts(const Conf&c){ const int W=c.num("w",720),H=c.num("h",1560),dpi=std::max(80,std::min(640,pc?c.num("dpi",H*160/600):std::min(W,H)*160/360));
  amend("vendor/etc/audio/audio_policy_config.xml",adjust_sound); amend("system/etc/init/resource_schedule_service.cfg",adjust_bare);
  amend("sys_prod/etc/window/resources/display_manager_config.xml",[&](std::string s){ s=between(s,"<dpi>","</dpi>",std::to_string(dpi)); s=between(s,"<cutoutArea>","<","0 0 0 0"); return between(s,"<defaultDisplayCutoutPath>","<",""); });
  amend("sys_prod/etc/settings_data/default_settings.json",[](std::string s){ for(auto k:{"settings.power.enable_hibernate","settings.power.hibernate_flag"}){ size_t i=s.find(std::string("\"")+k+"\""); if(i==s.npos)continue; i=s.find("\"value\"",i); if(i==s.npos)continue; i=s.find('"',s.find(':',i)); if(i!=s.npos&&s[i+1]=='1')s[i+1]='0'; } if(s.find("hibernate_flag")==s.npos){ size_t i=s.find("\"settings.power.enable_hibernate\""); if(i!=s.npos){ i=s.rfind('{',i); s.insert(i,"{ \"name\": \"settings.power.hibernate_flag\", \"value\": \"0\" },\n    "); } } return s; });
  amend("sys_prod/etc/xml/compose_package_content.xml",[](std::string s){ return replace_all(s,">yes<",">no<"); });
  amend("sys_prod/etc/audio/audio_volume_config.xml",[](std::string s){ return replace_all(s,"type=\"MUSIC\" minidx=\"0\" maxidx=\"15\" defaultidx=\"15","type=\"MUSIC\" minidx=\"0\" maxidx=\"15\" defaultidx=\""+std::string(pc?"8":"5")); });
  amend("sys_prod/etc/audio/audio_effect_config.xml",[](std::string s){ for(auto k:{"RECORD","TRANS","VOICE_MESSAGE"})s=replace_all(s,std::string("<devicePort type=\"DEVICE_TYPE_MIC\" effectChain=\"EFFECTCHAIN_")+k+"\"/>",""); return s; });
  if(c.get("apps","few")!="all")for(auto p:LISTS)amend(p,adjust_apps);
  std::string boot="/sys_prod/variant/region_comm/china/resource/media/audio/animationsounds/bootSound.ogg"; if(exists("/fw"+boot))amend(FILM_TEXT,[&](std::string s){ size_t i=s.find("\"cust.bootanimation.sounds\""); if(i==s.npos)return s; i=s.find('"',s.find(':',i)); if(i!=s.npos&&s[i+1]=='"')s.insert(i+1,boot); return s; });
  // (its ratio is in thousandths, of 3 s: with the 10 that stood here every app was asked a hundred times as often, 33 times a second. 9999 is the most it takes.)
  // every app watches its own main thread and has itself ended when it has not answered for six seconds, which is nothing here; those named by hiviewdfx.appfreeze.filter_bundle_name (one name fits) are spared, and with this all are: "mov w20, w0" becomes "mov w20, wzr"
  amend("system/lib64/platformsdk/libappkit_native.z.so",[](std::string s){ static const std::string what("\xf4\x03\x00\x2a\xc0\x02\x00\x35",8); size_t i=s.find(what); if(i==s.npos||i%4||s.find(what,i+1)!=s.npos||s.find("hiviewdfx.appfreeze.filter_bundle_name")==s.npos){ say("the check for frozen apps is not where it was"); return s; } return s.replace(i,4,std::string("\xf4\x03\x1f\x2a",4)); });
  if(is_dir("/fw/sys_prod/etc/param"))write_file(gen("sys_prod/etc/param/msh.para"),"const.bootanimation.bootsound=15\npersist.graphic.bootsound.enabled=1\n"+std::string(pc?"":"const.sys.radio.vendorlib.path=/vendor/lib64/libmsh_ril.z.so\n")+"const.graphics.rgba_1010108_supported=false\npersist.sys.graphic.hdrimage.enabled=0\npersist.sys.graphic.hdrvideo.enabled=0\nhilog.loggable.global=E\npersist.sys.abilityms.timeout_unit_time_ratio=10\nconst.sys.dfx.appfreeze.timeout_unit_time_ratio=9999\nhiviewdfx.appfreeze.filter_bundle_name=com.ohos.sceneboard\n"
    +std::string(c.num("anim",c.get("rows").empty()?0:1)?"":"persist.sys.graphic.animationscale=0\n") /* where the processor draws: no animations between pages, as the developer options can have it; without blur (persist.sys.graphic.blurEnabled) there would be black bars over the titles */ +(c.num("more",0)?"persist.bms.test-upgrade=true\n":"") /* first.h, pick_look */ +replace_all(c.get("para"),";","\n")+"\n");
  // the setup guide without the pages of Huawei's anti-theft lock and recovery keys: they ask Huawei's own trusted apps, which are not there
  if(is_dir("/fw/sys_prod/etc/oobe"))write_file(gen("sys_prod/etc/oobe/oobe_page.json"),"[{\"key\":\"activation_lock\",\"action\":\"delete\"},{\"key\":\"activation_lock_fail\",\"action\":\"delete\"},{\"key\":\"recover_key\",\"action\":\"delete\"},{\"key\":\"recovery_key_cloud\",\"action\":\"delete\"}]\n");
  std::string mask="255.255.255.0"; write_file(gen("system/etc/communication/netmanager_ext/ethernet_interfaces.json"),"{\n \"config_ethernet_interfaces\":[ { \"iface\":\"eth0\", \"caps\":[ 11, 12, 15 ], \"ip\":\"" IP "\", \"gateway\":\"" GW "\", \"dns\":\"" DNS "\", \"netmask\":\""+mask+"\", \"route\":\"0.0.0.0\", \"routemask\":\"0.0.0.0\" } ]\n}\n"); }

/** What a Huawei boot loader tells: the model, the country, the serial number (Identity.cmdline); and what the user has changed, in a file init reads first. */
static void identity(const Conf&c){ std::string v=variant(c),sn=c.get("device.serial"),l=read_file("/g/files/top/.fake/proc/cmdline"); while(!l.empty()&&isspace((unsigned char)l.back()))l.pop_back(); std::string o; for(size_t i=0;i<l.size();){ size_t e=l.find(' ',i); if(e==l.npos)e=l.size(); std::string w=l.substr(i,e-i),k=w.substr(0,w.find('=')); i=e+1; if(!w.empty()&&k!="ohos.boot.sn"&&k!="ohos.boot.msh_zone"&&k!="quiet")o+=w+" "; }
  if(!v.empty())o+="devmodel="+v+" certifiedModel="+(c.get("device.model").empty()?v:c.get("device.model"))+" "; if(is_dir("/fw/cust/hw/cn"))o+="vendorcountry=hw/cn "; if(!sn.empty())o+="oemSn="+sn+" "; o+="ohos.boot.msh_zone="+c.get("zone","UTC")+" ohos.boot.sn="+(sn.empty()?"0":sn)+" quiet\n"; // the last word is one nobody reads
  write_file(ROOT "/.fake/proc/cmdline",o); std::string own=read_file("/fw/sys_prod/variant/hw_oem/"+v+"/etc/param/hw_defaults.para")+read_file("/fw/sys_prod/etc/param/hw_defaults.para"),d; if(!c.get("device.name").empty())d+="const.product.name="+c.get("device.name")+"\nconst.product.marketname="+c.get("device.name")+"\n";
  if(!para(own,"const.hds.immersive_material_level").empty())d+="const.hds.immersive_material_level="+(c.get("rows").empty()||careful>0?"2":c.get("glass","1"))+"\n"; // where the processors draw, the least glass; the graphics chip does all of it
  write_file(ROOT "/.fake/proc/dsmm/dsl",d); say("model %s, serial number %s",v.c_str(),sn.c_str()); }

// ---- what the app tells while it runs ----
void set_battery(int level,int state){ static const char*const names[]={"Unknown","Charging","Discharging","Not charging","Full"}; std::string d=ROOT "/sys/class/power_supply/battery/",u="change@/devices/platform/msh_battery/power_supply/battery\nACTION=change\nDEVPATH=/devices/platform/msh_battery/power_supply/battery\nSUBSYSTEM=power_supply\nPOWER_SUPPLY_NAME=battery\n"; bool plug=state==1||state==4;
  std::vector<std::pair<std::string,std::string>> v={{"type","Battery"},{"present","1"},{"status",names[state>=0&&state<5?state:0]},{"health","Good"},{"technology","Li-ion"},{"temp","250"},{"voltage_now","4000000"},{"current_now","0"},{"current_avg","0"},{"charge_counter",std::to_string(level*40000)},{"charge_now",std::to_string(level*40000)},{"charge_full","4000000"},{"capacity",std::to_string(level)}};
  for(auto&[k,x]:v){ write_over(d+k,x+"\n"); std::string K=k; for(char&q:K)q=(char)toupper(q); u+="POWER_SUPPLY_"+K+"="+x+"\n"; } write_over(ROOT "/sys/class/power_supply/usb/type","USB\n"); write_over(ROOT "/sys/class/power_supply/usb/online",plug?"1\n":"0\n"); write_file(RUN "/uevent",u); }
/** Quarters by which the phone is turned, as Android counts them. */
static int turned; void set_turn(int q){ if(q>=0&&q<4)turned=q; write_over(ROOT "/dev/msh/rotation",std::to_string(turned)); }
void set_light(int v){ if(v>0&&v<256)write_over(ROOT "/dev/msh/brightness",std::to_string(v)); }
void set_zone(const std::string&z){ write_file(ROOT "/dev/msh/zone",(z.empty()?"UTC":z)+"\n"); }

/** The network HarmonyOS sees is always Wi-Fi; the packets go through QEMU's user network, whatever the phone is connected to (Main.cable, Net.java). */
static void network(){ auto num=[](const char*a){ unsigned b[4]; sscanf(a,"%u.%u.%u.%u",b,b+1,b+2,b+3); return (unsigned long)(b[0]|b[1]<<8|b[2]<<16|b[3]<<24); }; char t[200]; snprintf(t,sizeof t,"%lu 24 %lu %lu 2\n",num(IP),num(GW),num(DNS)); write_file(RUN "/net",t); write_file(ROOT "/dev/msh/net",t);
  write_file(ROOT "/dev/msh/wifi","ssid=Droidmony Wi-Fi\nbssid=02:6d:73:68:00:10\nrssi=-50\nfreq=5180\nspeed=866\nsecurity=2\nstandard=5\n"); write_file(ROOT "/dev/msh/sim","state=1\n"); write_file(ROOT "/dev/msh/sim1","state=1\n"); write_file(ROOT "/dev/msh/traffic","2 0 0 0 0\n3 0 0 0 0\n4 0 0 0 0\n");
  const char*const ifs[]={"lo","eth0","wlan0","rmnet0"}; for(int i=0;i<4;i++){ std::string d=std::string(ROOT "/sys/class/net/")+ifs[i]+"/"; bool e=i>0; char mac[20]; snprintf(mac,20,e?"02:6d:73:68:00:0%d":"00:00:00:00:00:0%d",i); std::vector<std::pair<const char*,std::string>> v={{"address",mac},{"mtu",e?"1500":"65536"},{"carrier","1"},{"operstate",e?"up":"unknown"},{"type",e?"1":"772"},{"speed","1000"},{"duplex","full"},{"ifindex",std::to_string(i+1)},{"flags",e?"0x1003":"0x9"}}; for(auto&[k,x]:v)write_over(d+k,x+"\n"); for(auto k:{"rx_bytes","tx_bytes","rx_packets","tx_packets","rx_errors","tx_errors","rx_dropped","tx_dropped"})write_over(d+"statistics/"+k,"0\n"); }
  std::string f=ROOT "/data/service/el1/public/wifi/device_config.conf",hex="44726f69646d6f6e792057692d4669"; if(read_file(f).find(hex)==std::string::npos)write_file(f,"[WifiDeviceConfig_0] {\n    <WifiDeviceConfig>\n    version=-1\n    instanceId=0\n    uid=1000\n    bssid=02:6d:73:68:00:10\n    userSelectBssid=\n    ssid=Droidmony Wi-Fi\n    HexSsid="+hex+"\n    hiddenSSID=0\n    keyMgmt=WPA-PSK\n    isAllowAutoConnect=1\n    preSharedKey=msh-no-password\n    wepTxKeyIndex=0\n    </WifiDeviceConfig>\n\n}\n"); }

int input_device(int n,const char*name,const std::string&what){ std::string N=std::to_string(n),dev=ROOT "/sys/devices/virtual/input/input"+N,ev=dev+"/event"+N,minor=std::to_string(64+n); mkdirs(ev); write_file(dev+"/name",std::string(name)+"\n"); write_file(dev+"/uevent",std::string("PRODUCT=6/1/1/1\nNAME=\"")+name+"\"\nPHYS=\"msh/input"+N+"\"\n"+what); write_file(ev+"/uevent","MAJOR=13\nMINOR="+minor+"\nDEVNAME=input/event"+N+"\n"); write_file(ev+"/dev","13:"+minor+"\n");
  link_to(dev+"/subsystem","../../../../../class/input"); link_to(ev+"/subsystem","../../../../../../class/input"); link_to(ROOT "/sys/class/input/input"+N,"../../devices/virtual/input/input"+N); link_to(ROOT "/sys/class/input/event"+N,"../../devices/virtual/input/input"+N+"/event"+N); link_to(ROOT "/sys/dev/char/13:"+minor,"../../devices/virtual/input/input"+N+"/event"+N);
  std::string p=ROOT "/dev/input/event"+N; mkfifo(p.c_str(),0600); chmod(p.c_str(),(mode_t)(01660|n)); return open(p.c_str(),O_RDWR|O_NONBLOCK|O_CLOEXEC); }
static void inputs(const Conf&c){ for(auto d:{ROOT "/dev/input",ROOT "/sys/dev",ROOT "/sys/devices/virtual/input",ROOT "/sys/class/input"})wipe(d); for(auto d:{ROOT "/dev/input",ROOT "/sys/dev/char",ROOT "/sys/class/input"})mkdirs(d);
  for(int&f:input)if(f>=0){ close(f); f=-1; } input[0]=input_device(0,"msh touch screen","PROP=2\nEV=b\nKEY=400 0 0 0 0 0\nABS=260800000000003\n"); write_file(ROOT "/sys/devices/virtual/input/input0/size",c.get("w","720")+" "+c.get("h","1560")); input[1]=input_device(1,"msh keys","PROP=0\nEV=3\nKEY=40000000 1e000000000000 0\n"); }

/** Where the engine can hand Vulkan to the graphics chip, the programs get the driver that does that (ios/guest/venus.sh) in place of the one that draws with the processor, and its length of rows (drivers/link.h). */
static void graphics(const Conf&c){ std::string r=c.get("rows"),d=r.empty()?"":read_file("/g/venus.so"); if(d.empty())return; const std::string p="vendor/lib64/passthrough/"; if(!write_file(gen(p+"vulkan.tu.so"),d)||!write_file(gen(p+"rows"),r))say("graphics: %s",strerror(errno)); }

/** What a computer's firmware needs besides (tools/stage.sh, pc): it reads the services of its own hardware from the files themselves; one USB port with nothing in it, without which Developer options end the Settings app; and its loader of graphics drivers finds ours only, under the computer's number. HUAWEI's language models are not there (ios/App/Spare.swift). */
static void computer(){ const std::string none=read_file("/g/files/system/etc/init/teecd.cfg"); for(auto f:{"CameraDaemon","hdf_devhost"})write_file(gen(std::string("chip_prod/etc/init/")+f+".cfg"),none.empty()?"{}\n":none); empty_dir("vendor/etc/vulkan/icd.d"); write_file(gen("vendor/etc/vulkan/icd.d/vulkan_driver_v210.json"),"{\"file_format_version\":\"1.0\",\"ICD\":{\"library_path\":\"/vendor/lib64/passthrough/vulkan.msh.so\",\"api_version\":\"1.3.231\"}}\n"); for(auto d:{"llm","aigc"}){ std::string p=std::string("sys_prod/variant/region_comm/china/ai_model/")+d; if(is_dir(fw(p)))empty_dir(p); } }
/** No drivers for copy protection: they never start here, and the browser stood still for two seconds whenever a page asked for them (tools/stage.sh). */
static void no_drm(){ const char*p="system/etc/drm/drm_plugin_lazyloding.cfg"; if(exists(fw(p)))write_file(gen(p),"{\"plugin_services\":{\"lazy_load_service\":[]}}\n"); }
static void computer_usb(){ const std::string s=ROOT "/sys/",g="devices/virtual/gadget_usb/gadget0",d="devices/virtual/dual_role_pd/port0"; for(auto p:{std::string("bus/usb/devices"),std::string("class/gadget_usb"),std::string("class/dual_role_pd"),g,d})mkdirs(s+p); write_over(s+g+"/state","DISCONNECTED\n"); link_to(s+"class/gadget_usb/gadget0","../../"+g); link_to(s+"class/dual_role_pd/port0","../../"+d); for(auto&[k,v]:std::map<std::string,std::string>{{"supported_modes","ufp dfp"},{"mode","ufp"},{"data_role","device"},{"power_role","sink"}})write_over(s+d+"/"+k,v); }

static bool mounted; /** The firmware's folders are laid out again at the next start. */
void prepare_anew(){ if(mounted)for(auto p:PARTS)umount2((std::string(ROOT "/")+p).c_str(),MNT_DETACH); mounted=false; }
/** Before every start of HarmonyOS. */
bool prepare(const Conf&c){ const bool want=careful<1&&c.get("drivers")!="old"&&exists("/new/msh"); if(want!=fresh)prepare_anew(); if(!mounted){ fresh=want; say("Droidmony's %s runtime and drivers",fresh?"newer":"older"); mkdirs(ROOT); wipe(BASE "/gen"); pc=device_type()=="2in1"; library(); texts(c); graphics(c); trust(); if(fresh){ hosts(); if(!pc)rotation(); } empty_dir("vendor/etc/init"); if(pc)computer(); else empty_dir("chip_prod/etc/init");
    for(auto p:PARTS){ std::string P=p,low; mkdirs(gen(P)); mkdirs(BASE "/up/"+P); mkdirs(BASE "/work/"+P); mkdirs(ROOT "/"+P); low=gen(P); if(fresh&&is_dir("/new/files/"+P))low+=":/new/files/"+P; if(is_dir("/g/files/"+P))low+=":/g/files/"+P; if(is_dir(fw(P+"/")))low+=":"+(P=="system"?std::string("/fw/system/system"):"/fw/"+P); else if(P!="cust"){ say("the firmware has no %s",p); return false; }
      std::string o="lowerdir="+low+",upperdir=" BASE "/up/"+P+",workdir=" BASE "/work/"+P+",index=off,xino=off,metacopy=off"; if(mount("overlay",(ROOT "/"+P).c_str(),"overlay",MS_NOATIME,o.c_str())){ say("%s: %s",p,strerror(errno)); return false; } } mounted=true; }
  for(auto&[n,t]:std::map<std::string,std::string>{{"bin","system/bin"},{"lib","system/lib"},{"etc","system/etc"},{"usr","system/usr"},{"init","system/bin/init"},{"chipset","vendor"}})link_to(ROOT "/"+n,t);
  wipe(ROOT "/dev/unix"); wipe(ROOT "/dev/__parameters__"); for(auto d:{"log","mnt/sandbox","mnt/data","updater","eng_system","eng_chipset","module_update","dev/unix/socket","dev/memcg","dev/cpuset","dev/cpuctl","dev/__parameters__","dev/msh","dev/bus/usb/001","storage","config","data","tmp","sys",".fake/proc/sys",".fake/proc/dsmm"})mkdirs(std::string(ROOT "/")+d);
  // what the runtime's processes share lies here, and is written all the time: in memory it never waits for the disk
  mkdirs(RUN); static bool ram; if(!ram){ wipe(RUN); ram=!mount("run",RUN,"tmpfs",MS_NOSUID|MS_NODEV,"mode=0755,size=2g"); if(!ram)say("%s: %s",RUN,strerror(errno)); } wipe(RUN); identity(c); inputs(c); network(); no_drm(); if(pc)computer_usb(); set_battery(c.num("battery",100),c.num("charging",1)); set_zone(c.get("zone","UTC")); set_turn(-1); return exists(ROOT "/system/bin/init"); }

/** For the comparison with Firmware.kt: host --adjust library|sound|bare|apps IN OUT [ENTRY CALLS | CHOICE] */
int adjust_main(int n,char**a){ if(n<5)return 2; std::string k=a[2],s=read_file(a[3]); if(k=="library"&&n>6){ std::set<int> ours; std::string c=read_file(a[6]); for(size_t i=0;(i=c.find("X(",i))!=c.npos;i+=2)if(isdigit((unsigned char)c[i+2]))ours.insert(atoi(c.c_str()+i+2)); std::string t=adjust_library(s,strtoull(a[5],nullptr,16),ours); write_file(std::string(a[4])+".stubs",t); } else if(k=="sound")s=adjust_sound(s); else if(k=="bare")s=adjust_bare(s); else if(k=="apps"){ if(n>5)chosen.read(read_file(a[5])); s=adjust_apps(s); } else return 2; return !write_file(a[4],s); }

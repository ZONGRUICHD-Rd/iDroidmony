// The machine's side of the chip's secrets (ios/guest/chip.h), run as the first program of a small Linux: "/lines" is what ios/test/secrets.swift has written. Are they made once, kept, and never replaced?
#define main host_main
#include "../guest/host.cc"
#undef main
#include "../guest/prepare.cc"
static bool all=true; static void is(const char*w,bool ok){ printf("%s: %s\n",w,ok?"good":"BAD"); all=all&&ok; }
int main(){ mount("proc","/proc","proc",0,nullptr); mount("dev","/dev","devtmpfs",0,nullptr); mkdirs(ROOT); std::string h=CHIP "/huks/"; uint64_t t=ms(); is("keys",chip_keys()); printf("in %d ms\n",(int)(ms()-t));
  std::string r=read_file(h+"root"),k=read_file(h+"token"); is("their sizes",r.size()==32&&k.size()==64); is("chance",r!=std::string(32,0)&&k.substr(0,32)!=k.substr(32)&&r!=k.substr(0,32)); is("both services have the same token key",read_file(CHIP "/user_auth/token")==k); is("a place for the PIN's",is_dir(CHIP "/pin_auth")); struct stat s; is("nobody else reads them",!stat((h+"root").c_str(),&s)&&(s.st_mode&0777)==0600);
  is("again: the same",chip_keys()&&read_file(h+"root")==r&&read_file(h+"token")==k); is("no certificates yet",!chip_whole());
  std::string l=read_file("/lines"); std::vector<std::string> v; for(size_t i=0,e;(e=l.find('\n',i))!=l.npos;i=e+1)v.push_back(l.substr(i,e-i)); is("ten lines",v.size()==10);
  for(size_t i=1;i<v.size();i++)order(v[i]); is("one is missing: none is kept",!chip_whole()&&!exists(h+"ca.der")); order("Q"); order("Q x"); order("Q root.der"); for(auto&x:v)order(x); is("all of them",chip_whole());
  int same=0; for(auto n:CHIP_PARTS)same+=read_file(h+n)==read_file(std::string("/want/")+n)&&read_file(h+n).size()>64; is("byte for byte",same==9); std::string was=read_file(h+"device.key"); std::string o=v[0]; for(auto&x:v)if(x.rfind("Q device.key ",0)==0)x="Q device.key "+std::string(400,'M'); for(auto&x:v)order(x); is("never replaced",read_file(h+"device.key")==was&&read_file(h+"root")==r);
  unlink((CHIP "/user_auth/token")); is("the token key is put right",chip_keys()&&read_file(CHIP "/user_auth/token")==k); printf("chip: %s\n",all?"GOOD":"BAD"); fflush(stdout); sync(); reboot(LINUX_REBOOT_CMD_POWER_OFF); }

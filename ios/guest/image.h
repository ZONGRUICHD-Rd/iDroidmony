#pragma once
// A part of the firmware is mounted as what it is: EROFS like most of them, or ext4, as the biggest part of the MateBook's seems to be. native/image.cc reads the same two.
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <unistd.h>
#include <string>
/** "erofs", "ext4", or "" with what is there instead. */
static std::string image_kind(const char*dev,std::string&why){ uint8_t b[2048]; int f=open(dev,O_RDONLY|O_CLOEXEC); ssize_t n=f<0?-1:pread(f,b,sizeof b,0); if(n!=(ssize_t)sizeof b){ why=n<0?strerror(errno):"cut off"; if(f>=0)close(f); return ""; } close(f);
  uint32_t m; uint16_t x; memcpy(&m,b+1024,4); memcpy(&x,b+1080,2); if(m==0xe0f5e1e2)return "erofs"; if(x==0xef53)return "ext4"; bool none=true; for(auto c:b)none&=!c; char s[64]; snprintf(s,sizeof s,"begins with %08x",m); why=none?"empty":s; return ""; }
/** Nothing, or why it cannot be read. "noload": nobody writes here, so a journal has nothing to say. */
static std::string image_mount(const char*dev,const char*at){ std::string why,k=image_kind(dev,why); if(k.empty())return why; if(!mount(dev,at,k.c_str(),MS_RDONLY,k=="ext4"?"noload":nullptr))return ""; return k+": "+strerror(errno); }

// phone.cc for the others
#pragma once
#include "../../protocol/disp.h"
#include "../../protocol/phone.h"
#include <string>
void phone_open(int port); bool phone_tell(uint32_t kind,uint32_t id,const void*p,size_t n,const void*p2=nullptr,size_t n2=0); bool phone_ask(uint32_t kind,const void*p,size_t n,std::string&answer,int limit=5000,const void*p2=nullptr,size_t n2=0);
void phone_vibrator(int s); void phone_sensors(int s); void phone_camera(int s); bool phone_video(int s,DMsg&d,int fd); void phone_light(uint32_t v); // each is one connection of a driver, and returns when it ends
bool phone_hear(uint32_t id,DRing*r,uint32_t rate,uint32_t ch,uint32_t fmt,uint32_t fb); void phone_deaf(uint32_t id);
int screen_shared(size_t n,uint32_t*id); // screen.cc: memory that the engine sees, and its number
uint32_t screen_number(int fd,size_t n); // the engine's number for a picture of `n` bytes at least that screen.cc has made, or 0

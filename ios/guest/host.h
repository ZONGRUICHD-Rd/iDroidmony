// The first program of the virtual machine: what Android and Droidmony's app are for HarmonyOS on a phone. See host.cc
#pragma once
#include <atomic>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <functional>
#include <map>
#include <string>
#include <vector>
#define BASE "/drmy/c"          // on the data disk: this container
#define ROOT BASE "/root"       // HarmonyOS' "/"
#define RUN BASE "/run"         // the runtime looks for it beside its root
#define RT runtime()          // Droidmony's: the one that came with the app (/new), or the release's (/g)
const char*runtime();
// QEMU's user network
#define IP "10.0.2.15"
#define GW "10.0.2.2"
#define DNS "10.0.2.3"
/** Settings: words "drmy.key=value" of the kernel's command line, set by the app. %XX stands for what a word can not hold. */
struct Conf{ std::map<std::string,std::string> m; std::string get(const std::string&k,const std::string&or_="")const{ auto i=m.find(k); return i==m.end()||i->second.empty()?or_:i->second; } int num(const std::string&k,int or_)const{ auto v=get(k); return v.empty()?or_:atoi(v.c_str()); } };
void say(const char*f,...) __attribute__((format(printf,1,2)));
std::string read_file(const std::string&p); bool write_file(const std::string&p,const std::string&s,mode_t m=0644); void write_over(const std::string&p,const std::string&s); bool exists(const std::string&p); bool is_dir(const std::string&p); void mkdirs(const std::string&p,mode_t m=0755); std::vector<std::string> list_dir(const std::string&p); void wipe(const std::string&p);
int keyboard(); std::string device_type(); bool prepare(const Conf&c); void prepare_anew(); void set_battery(int level,int state); void set_zone(const std::string&z); void set_turn(int quarters); void set_light(int v); int input_device(int n,const char*name,const std::string&what); int adjust_main(int n,char**a); /** The choice of apps (apps.h). on: there is one. list: the chosen ones, sorted; many of `of`; whole: all of them; always: how many there is no choice about; offer: "NAME:1" for a usual one, "NAME:2" for one of the others */
struct Picked{ bool on=false,whole=false; int many=0,of=0,always=0; std::string list,offer; }; Picked pick_apps(const Conf&c); std::string film_file(); std::string film_name(const std::string&p);
extern int careful;              // how many starts in a row have failed: what is new is left out then, one after the other (host.cc, Trial)
extern int input[4];            // the pipes HarmonyOS takes for the kernel's devices: touch screen, buttons, keyboard, mouse
extern std::atomic<int> slow;    // how many times slower the time runs in the machine
// screen.cc
bool screen_open(int w,int h,int hz,int dpi); bool screen_listen(uint64_t magic); void screen_forget(); extern volatile uint64_t frames; extern volatile int asleep; extern bool layers; // the engine takes lists of pictures
void app_event(const char*f,...) __attribute__((format(printf,1,2))); void app_sound(const void*p,size_t n);

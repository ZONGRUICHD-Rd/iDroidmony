// One place for each library, the same in every process. HarmonyOS' loader maps the libraries of each program in an order of its own (it shuffles them, shuffle_loadtasks), so two programs hardly ever have one at the same address, whatever the kernel does. To a processor that is all the same;
// to the engine that runs all of this on an iPhone it is not: it keeps what it has translated by address, and would translate each library once for each program. So who loads a library first writes down here how much room it wanted, and the others get a place of its own for it.
// Only where addresses are not random anyway (ios/guest/host.cc has turned that off). If the place is taken, the kernel chooses one as ever.
#pragma once
#include "arena.h"
constexpr u64 LIBS=0x3000000000ul,LIBS_END=0x3f00000000ul,LIBC_AT=0x2f00000000ul,LIB_ALIGN=256ul<<10 /* the loader's own */;
enum{ NOREPLACE=0x100000 };
/** Whether addresses are to be the same everywhere. */
inline bool libs_on(){ static int k; if(!k){ i64 p=sc(92,0xffffffff); k=p>=0&&p&0x40000?1:2; } return k==1; }
static u16 lib_fd[1024]; static u32 lib_turn[1024],lib_turns,lib_open,lib_batch;   // which library (its number + 1) is behind an open file and not mapped yet, and when it was opened; whether there is any; whether one was opened since the last shuffling
static u64 lib_room,lib_len;                                                          // the last room taken without saying for whom
/** The program has opened p for reading. */
static void lib_opened(i64 fd,const char*p){ if(fd<0||fd>=1024||!libs_on()||!arena_have())return; u64 h=0xcbf29ce484222325ul; const char*q=p; for(;*q;q++)h=(h^(u8)*q)*0x100000001b3ul; __atomic_store_n(&lib_fd[fd],(u16)0,__ATOMIC_RELAXED); if(q-p<4||q[-3]!='.'||q[-2]!='s'||q[-1]!='o')return; if(!h)h=1;
  for(u32 i=(u32)(h>>40),n=0;n<64;n++,i++){ Lib&l=A->lib[i&=NLIB-1]; u64 k=__atomic_load_n(&l.key,__ATOMIC_ACQUIRE); if(!k&&__atomic_compare_exchange_n(&l.key,&k,h,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE))k=h; if(k!=h)continue;
    lib_turn[fd]=__atomic_add_fetch(&lib_turns,1u,__ATOMIC_RELAXED); __atomic_store_n(&lib_fd[fd],(u16)(i+1),__ATOMIC_RELEASE); __atomic_store_n(&lib_open,1u,__ATOMIC_RELEASE); __atomic_store_n(&lib_batch,1u,__ATOMIC_RELEASE); return; } }
/** getrandom: the loader has opened the libraries of a program and asks for a number to shuffle them by. If there is none "yet", which Linux may answer to who does not want to wait, it leaves them in the order in which it has opened them; and only by that can be told for which one it takes room. */
static bool lib_shuffle(u64 n,u64 flags){ return n==8&&flags==1&&__atomic_exchange_n(&lib_batch,0u,__ATOMIC_ACQ_REL); }
/** It wanted this much room. Whoever is first gives it its place. */
static void lib_learn(Lib&l,u64 n){ if(__atomic_load_n(&l.len,__ATOMIC_ACQUIRE)||!n||n>1ul<<30)return; u64 z=0,at=LIBS+__atomic_fetch_add(&A->lib_top,n+LIB_ALIGN-1&~(LIB_ALIGN-1),__ATOMIC_ACQ_REL); if(at+n>LIBS_END)return; if(__atomic_compare_exchange_n(&l.at,&z,at,false,__ATOMIC_ACQ_REL,__ATOMIC_ACQUIRE))__atomic_store_n(&l.len,n,__ATOMIC_RELEASE); }
static bool lib_put(const Lib&l,u64*x,i64&r){ return (r=sc(N_mmap,l.at,x[1],x[2]&7,(x[3]&~0x1040ul)|NOREPLACE,x[4],x[5]))==(i64)l.at; }
/** mmap: r is the answer, or it is not about a library that is known. The loader first takes room with nothing in it, enough to move the library to an even address, and then maps the file into that. */
static bool lib_mmap(u64*x,i64&r){ if(!__atomic_load_n(&lib_open,__ATOMIC_ACQUIRE)||(x[3]&3)!=2)return false; u64 n=x[1]+4095&~4095ul; int fd=(int)x[4]; bool anon=x[3]&0x20;
  if(anon&&!x[0]&&!(x[2]&7)&&!(x[3]&(0x10|NOREPLACE))){ u32 past=0; for(;;){ int f=-1; u32 t=~0u; for(int i=0;i<1024;i++)if(__atomic_load_n(&lib_fd[i],__ATOMIC_ACQUIRE)&&lib_turn[i]>past&&lib_turn[i]<t)t=lib_turn[f=i]; // the one opened first; one that wants another size is not what this is about
      if(f<0){ if(!past)__atomic_store_n(&lib_open,0u,__ATOMIC_RELEASE); break; } u16 k=__atomic_load_n(&lib_fd[f],__ATOMIC_ACQUIRE); if(!k){ past=t; continue; } Lib&l=A->lib[k-1]; u64 m=__atomic_load_n(&l.len,__ATOMIC_ACQUIRE); if(sc(25,(u64)f,1)<0){ __atomic_store_n(&lib_fd[f],(u16)0,__ATOMIC_RELEASE); continue; } /* closed: it was there already */ if(!m){ lib_learn(l,n); m=__atomic_load_n(&l.len,__ATOMIC_ACQUIRE); if(!m)break; } if(m==n&&lib_put(l,x,r)){ lib_room=(u64)r; lib_len=n; return true; } past=t; }
    lib_len=0; r=sc(N_mmap,0,x[1],0,x[3]&~0x1040ul,x[4],x[5]); if(r>0||r<-4096){ lib_room=(u64)r; lib_len=n; } return true; }
  // Before that it maps the head of the file and its tables, each by itself and wherever there is room: that is not the library yet.
  if(anon||x[5]||fd<0||fd>=1024||!(x[3]&0x10)||!lib_len||x[0]<lib_room||x[0]-lib_room>=lib_len)return false; u16 k=__atomic_exchange_n(&lib_fd[fd],(u16)0,__ATOMIC_ACQ_REL); if(!k)return false; Lib&l=A->lib[k-1];
  if(__atomic_load_n(&l.len,__ATOMIC_ACQUIRE)==lib_len&&l.at==lib_room)__atomic_fetch_add(&A->lib_kept,1u,__ATOMIC_RELAXED); else{ __atomic_fetch_add(&A->lib_else,1u,__ATOMIC_RELAXED); lib_learn(l,lib_len); } lib_len=0; return false; }

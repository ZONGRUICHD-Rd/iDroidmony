// How fast time runs while HarmonyOS starts on a phone that is too slow for real time (host.cc, governor). Time that runs at 1/6 gives its programs six times as long for what has to be done in time. But where all of them only wait,
// the waiting takes six times as long as well: in a recording from a phone the first start stood still for 24 seconds with processors at 0 %. So time runs as on the wall while nothing is calculated, and slowly again as soon as something is.
#pragma once
/** `now`: time runs at 1/now, `most`: as slowly as this phone needs it, `load`: how busy all processors were since the last look (%), `rest`: how many looks in a row found nothing to do. A single busy thread is 25 % of four processors. */
static inline int start_pace(int now,int most,int load,int&rest){ if(load>=15){ rest=0; return most; } if(load<8)rest++; else rest=0; return rest>=2?1:now; }
/** Until the next look, in µs on the wall: soon where work would have to be noticed. */
static inline int start_look(int now){ return now==1?200000:500000; }

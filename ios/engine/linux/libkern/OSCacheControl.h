// Stands for a header of Apple's where the engine is built for Linux, to be tested there (ios/engine/engine.sh linux).
#pragma once
#define sys_icache_invalidate(p, n) __builtin___clear_cache((char *)(p), (char *)(p) + (n))

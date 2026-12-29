// Stands for a header of Apple's where the engine is built for Linux, to be tested there (ios/engine/engine.sh linux).
#pragma once
#include <pthread.h>
#include <stdint.h>
#include <time.h>
/* Counts at 24 MHz, as on the phone. */
static inline uint64_t mach_absolute_time(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 24000000 + (uint64_t)t.tv_nsec * 24 / 1000; }
static inline int pthread_cond_timedwait_relative_np(pthread_cond_t *c, pthread_mutex_t *m, const struct timespec *r) { struct timespec t; clock_gettime(CLOCK_REALTIME, &t); t.tv_sec += r->tv_sec; t.tv_nsec += r->tv_nsec; if (t.tv_nsec >= 1000000000) t.tv_nsec -= 1000000000, t.tv_sec++; return pthread_cond_timedwait(c, m, &t); }

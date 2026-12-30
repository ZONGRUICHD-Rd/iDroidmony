// Stands for a header of Apple's where the engine is built for Linux, to be tested there (ios/engine/engine.sh linux).
#pragma once
#include <mach/mach_time.h>
#include <stddef.h>
#define THREAD_BASIC_INFO_COUNT 0
#define THREAD_BASIC_INFO 0
#define KERN_SUCCESS 0
#define TH_STATE_RUNNING 1
typedef unsigned mach_msg_type_number_t, mach_port_t; typedef struct { struct { long seconds, microseconds; } user_time, system_time; int run_state; } thread_basic_info_data_t, *thread_info_t;
#define mach_thread_self() 0u
#define mach_task_self() 0u
#define mach_port_deallocate(t, p) ((void)(p))
#define thread_info(t, k, i, n) ((void)(i), (void)(n), 1)

// SPDX-License-Identifier: GPL-2.0
/*
 * A machine whose time runs slower than the clock on the wall. HarmonyOS watches itself: what does not answer within some seconds is killed and started again. On an emulated processor
 * everything takes a multiple of the time it was made for, so services that only were slow would be killed for ever. With time slowed down as well, the relation is right again.
 *   echo K > /sys/module/slow/parameters/times      (1, 2, 3, 4, 6, 8 or 12)
 * The clocks read the same counter, but take it for K times as fast; the timers are told the same. Not part of Linux: ios/guest/kernel.sh puts it into kernel/time/.
 */
#include <linux/clocksource.h>
#include <linux/clockchips.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/sched_clock.h>
#include <linux/smp.h>
#include <clocksource/arm_arch_timer.h>
#include "tick-internal.h"

static DEFINE_MUTEX(lock);
static unsigned int times = 1;
static u64 read_counter(struct clocksource *c) { return arch_timer_read_counter(); }
#define CLOCK(n) { .name = "slow" #n, .rating = 50, .read = read_counter, .mask = CLOCKSOURCE_MASK(56), .flags = CLOCK_SOURCE_IS_CONTINUOUS, .vdso_clock_mode = VDSO_CLOCKMODE_ARCHTIMER }
static struct { unsigned int k; struct clocksource c; } clocks[] = { { 1, CLOCK(1) }, { 2, CLOCK(2) }, { 3, CLOCK(3) }, { 4, CLOCK(4) }, { 6, CLOCK(6) }, { 8, CLOCK(8) }, { 12, CLOCK(12) } };

static u64 notrace read_sched(void) { return arch_timer_read_counter(); }
static void timer(void *k) { struct clock_event_device *d = tick_get_device(smp_processor_id())->evtdev; if (d) clockevents_update_freq(d, arch_timer_get_rate() * *(unsigned int *)k); }

static int set(const char *s, const struct kernel_param *p)
{
	unsigned int k, i; int r = kstrtouint(s, 0, &k);

	if (r)
		return r;
	mutex_lock(&lock);
	if (k == times) {
		mutex_unlock(&lock);
		return 0;
	}
	for (i = 0; i < ARRAY_SIZE(clocks); i++) {
		if (clocks[i].k != k)
			continue;
		if (k > times) { /* timers that are early only look again, late ones would be missed */
			r = timekeeping_notify(&clocks[i].c);
			if (r) {
				mutex_unlock(&lock);
				return r;
			}
		}
		on_each_cpu(timer, &k, 1);
		if (k < times) {
			r = timekeeping_notify(&clocks[i].c);
			if (r) {
				on_each_cpu(timer, &times, 1);
				mutex_unlock(&lock);
				return r;
			}
		}
		sched_clock_register(read_sched, 56, (unsigned long)arch_timer_get_rate() * k); /* a slower one, too: kernel.sh */
		times = k;
		mutex_unlock(&lock);
		pr_info("slow: %u\n", k);
		return 0;
	}
	mutex_unlock(&lock);
	return -EINVAL;
}
static const struct kernel_param_ops ops = { .set = set, .get = param_get_uint };
module_param_cb(times, &ops, &times, 0644);

static int __init start(void)
{
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(clocks); i++)
		clocksource_register_khz(&clocks[i].c, arch_timer_get_rate() / 1000 * clocks[i].k);
	return 0;
}
device_initcall(start);

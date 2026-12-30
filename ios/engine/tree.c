// tree.c: the device tree, which tells Linux what the machine is made of.
#include "devices.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static uint8_t st[16384], names[2048]; static size_t sn, nn;
static void u32(uint32_t v) { v = __builtin_bswap32(v); memcpy(st + sn, &v, 4); sn += 4; }
static void bytes(const void *p, size_t n) { memcpy(st + sn, p, n); sn += n; while (sn & 3) st[sn++] = 0; }
static void node(const char *n) { u32(1); bytes(n, strlen(n) + 1); }
static void end(void) { u32(2); }
static void prop(const char *n, const void *p, size_t len) { size_t i = 0; while (i < nn && strcmp((char *)names + i, n)) i += strlen((char *)names + i) + 1; if (i >= nn) { i = nn; strcpy((char *)names + nn, n); nn += strlen(n) + 1; } u32(3); u32((uint32_t)len); u32((uint32_t)i); bytes(p, len); }
static void text(const char *n, const char *s) { prop(n, s, strlen(s) + 1); }
static void cells(const char *n, size_t k, const uint32_t *c) { uint32_t b[512]; for (size_t i = 0; i < k; i++) b[i] = __builtin_bswap32(c[i]); prop(n, b, 4 * k); }
#define CELLS(n, ...) cells(n, sizeof((uint32_t[]){__VA_ARGS__}) / 4, (uint32_t[]){__VA_ARGS__})
#define WIDE(v) (uint32_t)((uint64_t)(v) >> 32), (uint32_t)(v)
#define TEXTS(n, s) prop(n, s, sizeof(s)) /* several, each with its end */
enum { GIC = 1, ITS, CLK, CPU };
static void at(char *b, const char *n, uint64_t a) { static const char h[] = "0123456789abcdef"; char t[17]; int k = 0; do t[k++] = h[a & 15]; while (a >>= 4); b += strlen(strcpy(b, n)); *b++ = '@'; while (k) *b++ = t[--k]; *b = 0; }

uint8_t *dm_tree(int cpus, int big, uint64_t ram, uint64_t size, uint64_t initrd, uint64_t initrd_size, const char *words, size_t *len) {
    char b[40]; sn = nn = 0; node(""); CELLS("interrupt-parent", GIC); CELLS("#size-cells", 2); CELLS("#address-cells", 2); text("model", "droidmony"); text("compatible", "linux,dummy-virt"); prop("dma-coherent", "", 0);
    node("chosen"); text("bootargs", words); CELLS("linux,initrd-start", WIDE(initrd)); CELLS("linux,initrd-end", WIDE(initrd + initrd_size)); at(b, "/serial", DM_UART); text("stdout-path", b); uint32_t r[8]; for (int i = 0; i < 8; i++) {
#ifdef __APPLE__
        r[i] = arc4random();
#else
        r[i] = (uint32_t)rand();
#endif
    } prop("rng-seed", r, sizeof r); end();
    at(b, "memory", ram); node(b); text("device_type", "memory"); CELLS("reg", WIDE(ram), WIDE(size)); end();
    node("psci"); TEXTS("compatible", "arm,psci-1.0\0arm,psci-0.2"); text("method", "hvc"); end();
    node("cpus"); CELLS("#size-cells", 0); CELLS("#address-cells", 1); for (int i = 0; i < cpus; i++) { at(b, "cpu", (uint64_t)i); node(b); text("device_type", "cpu"); text("compatible", "arm,armv8"); text("enable-method", "psci"); CELLS("reg", (uint32_t)i); CELLS("phandle", (uint32_t)(CPU + i)); if (big > 0 && big < cpus) CELLS("capacity-dmips-mhz", i < big ? 1024 : 512); end(); }
    // which of them are fast: Linux then puts there what has the most to do. It reads the numbers only of processors that stand in a map
    if (big > 0 && big < cpus) { node("cpu-map"); node("cluster0"); for (int i = 0; i < cpus; i++) { snprintf(b, sizeof b, "core%d", i); node(b); CELLS("cpu", (uint32_t)(CPU + i)); end(); } end(); end(); } end();
    node("timer"); text("compatible", "arm,armv8-timer"); prop("always-on", "", 0); CELLS("interrupts", 1, 13, 4, 1, 14, 4, 1, 11, 4, 1, 10, 4); end();
    at(b, "interrupt-controller", DM_GICD); node(b); text("compatible", "arm,gic-v3"); CELLS("#interrupt-cells", 3); prop("interrupt-controller", "", 0); CELLS("reg", WIDE(DM_GICD), 0, 0x10000, WIDE(DM_GICR), 0, 0xf60000); CELLS("#address-cells", 2); CELLS("#size-cells", 2); prop("ranges", "", 0); CELLS("phandle", GIC);
    at(b, "msi-controller", DM_ITS); node(b); text("compatible", "arm,gic-v3-its"); prop("msi-controller", "", 0); CELLS("#msi-cells", 1); CELLS("reg", WIDE(DM_ITS), 0, 0x20000); CELLS("phandle", ITS); end(); end();
    node("clock"); text("compatible", "fixed-clock"); CELLS("#clock-cells", 0); CELLS("clock-frequency", 24000000); CELLS("phandle", CLK); end();
    at(b, "serial", DM_UART); node(b); TEXTS("compatible", "arm,pl011\0arm,primecell"); CELLS("reg", WIDE(DM_UART), 0, 0x1000); CELLS("interrupts", 0, DM_IRQ_UART - 32, 4); CELLS("clocks", CLK, CLK); TEXTS("clock-names", "uartclk\0apb_pclk"); end();
    at(b, "rtc", DM_RTC); node(b); TEXTS("compatible", "arm,pl031\0arm,primecell"); CELLS("reg", WIDE(DM_RTC), 0, 0x1000); CELLS("interrupts", 0, DM_IRQ_RTC - 32, 4); CELLS("clocks", CLK); text("clock-names", "apb_pclk"); end();
    at(b, "pcie", DM_MMIO); node(b); text("compatible", "pci-host-ecam-generic"); text("device_type", "pci"); CELLS("#address-cells", 3); CELLS("#size-cells", 2); CELLS("#interrupt-cells", 1); CELLS("bus-range", 0, 0); CELLS("linux,pci-domain", 0); prop("dma-coherent", "", 0); CELLS("reg", WIDE(DM_ECAM), 0, 0x100000); CELLS("msi-map", 0, ITS, 0, 0x10000);
    CELLS("ranges", 0x02000000, 0, (uint32_t)DM_MMIO, WIDE(DM_MMIO), 0, (uint32_t)DM_MMIO_SIZE, 0x43000000, WIDE(DM_HIGH), WIDE(DM_HIGH), WIDE(DM_HIGH_SIZE)); uint32_t m[32 * 10]; for (uint32_t s = 0; s < 32; s++) memcpy(m + 10 * s, (uint32_t[]){s << 11, 0, 0, 1, GIC, 0, 0, 0, DM_IRQ_PCI - 32 + s, 4}, 40); cells("interrupt-map", 320, m); CELLS("interrupt-map-mask", 0xf800, 0, 0, 7); end();
    end(); u32(9); size_t all = 40 + 16 + sn + nn; uint8_t *o = calloc(1, all); if (!o) return NULL; uint32_t h[10] = {0xd00dfeed, (uint32_t)all, 56, (uint32_t)(56 + sn), 40, 17, 16, 0, (uint32_t)nn, (uint32_t)sn}; for (int i = 0; i < 10; i++) h[i] = __builtin_bswap32(h[i]); memcpy(o, h, 40); memcpy(o + 56, st, sn); memcpy(o + 56 + sn, names, nn); *len = all; return o;
}

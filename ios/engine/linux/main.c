// main.c: runs the machine on an ARM server or a Mac, for tests: dvm KERNEL INITRD FOLDER "WORDS" [NAME=IMAGE | NAME:=IMAGE (writable)]...   CPUS MEM W H JIT STATS in the environment; the last picture goes to FOLDER/shot.ppm
// LAYERS=1: the program gets lists of pictures (DmConfig.layers); DUMP=N: the first N of either go to FOLDER/pic-I.bin (width, height, dots) or list-I.bin (width, height, how many, then each DmLayer with the memory behind it), for ios/test/screen.py
#include "../board.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "phone.h"
static const char *folder; static int num(const char *n, int d) { return getenv(n) ? atoi(getenv(n)) : d; } static unsigned long long pictures; static int dump;
static FILE *out(const char *what, unsigned long long i) { char a[300]; snprintf(a, 300, "%s/%s-%llu.bin", folder, what, i); return fopen(a, "wb"); }
static void layers(void *me, uint64_t n, const DmLayer *l, uint32_t k, uint32_t w, uint32_t h) { (void)me; if (n <= (unsigned)dump) { FILE *f = out("list", n); uint32_t a[4] = {w, h, k, sizeof *l}; fwrite(a, 4, 4, f); for (uint32_t i = 0; i < k; i++) { DmLayer c = l[i]; if (c.at) c.size = (size_t)c.row * (uint32_t)(c.crop[1] + c.crop[3]); fwrite(&c, sizeof c, 1, f); if (c.at) fwrite(c.at, 1, c.size, f); } fclose(f); } if (n == 1) fprintf(stderr, "the first list: %u pictures\n", k); dm_shown(n, 1); }
static void picture(void *me, const uint8_t *p, uint32_t w, uint32_t h, uint32_t s) { (void)me; pictures++; if (pictures <= (unsigned)dump) { FILE *f = out("pic", pictures); uint32_t a[2] = {w, h}; fwrite(a, 4, 2, f); for (uint32_t y = 0; y < h; y++) fwrite(p + (size_t)y * s, 4, w, f); fclose(f); } static time_t last; time_t t = time(NULL); if (t - last < 2) return; last = t; char a[300], b[300]; snprintf(a, 300, "%s/shot.tmp", folder); snprintf(b, 300, "%s/shot.ppm", folder); FILE *f = fopen(a, "wb"); if (!f) return; fprintf(f, "P6 %u %u 255\n", w, h); uint8_t *r = malloc(3 * w); for (uint32_t y = 0; y < h; y++) { for (uint32_t x = 0; x < w; x++) memcpy(r + 3 * x, p + (size_t)y * s + 4 * x, 3); fwrite(r, 3, w, f); } free(r); fclose(f); rename(a, b); snprintf(b, 300, "%s/pictures", folder); if ((f = fopen(b, "w"))) fprintf(f, "%llu\n", pictures), fclose(f); }
int main(int n, char **v) { if (n < 5) return 2; folder = v[3]; dump = num("DUMP", 0); char ctl[300], snd[300], dev[300], ser[300]; snprintf(dev, 300, "%s/dev", folder); snprintf(ctl, 300, "%s/ctl", folder); snprintf(snd, 300, "%s/snd", folder); snprintf(ser, 300, "%s/serial.log", folder);
    DmConfig c = {.kernel = v[1], .initrd = v[2], .words = v[4], .cpus = num("CPUS", 4), .memory = num("MEM", 4096), .width = (uint32_t)num("W", 480), .height = (uint32_t)num("H", 1040), .jit = (size_t)num("JIT", 384) << 20, .ports = {ctl, snd, dev}, .serial = ser, .picture = picture, .layers = num("LAYERS", 0) ? layers : NULL, .vulkan = getenv("VULKAN"), .stats = num("STATS", 0)};
    for (int i = 5; i < n && c.disks < 12; i++) { char *e = strchr(v[i], '='); if (!e) return 2; int rw = e[-1] == ':'; c.disk[c.disks++] = (DmDisk){strndup(v[i], (size_t)(e - v[i] - rw)), e + 1, !rw}; } const char *e = NULL;
#ifdef __APPLE__
    if (getenv("SPLIT")) e = dm_jit(c.jit, &c.jit_rx, &c.jit_rw); c.ram = dm_apart((size_t)c.memory << 20); // as in the app
#endif
    if (!e) e = dm_create(&c); if (e) { fprintf(stderr, "%s\n", e); return 1; } pthread_t pt; if (getenv("PHONE")) pthread_create(&pt, NULL, phone_plays, dev); int r = dm_run(); fprintf(stderr, "end: %d\n", r); return r; }

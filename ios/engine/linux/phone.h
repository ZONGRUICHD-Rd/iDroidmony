// phone.h: plays the app's part of protocol/phone.h for ios/test/phone.cc (PHONE=1): a phone with one sensor, one camera, a microphone and a video chip that all give what the other side can check. Like ios/App/Phone.swift, without a phone.
#include "../../../protocol/phone.h"
#include <pthread.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
static int pl = -1; static pthread_mutex_t plm = PTHREAD_MUTEX_INITIALIZER; static uint8_t *cam_at, *film_at; static uint32_t cam_id, shots; static int free_slots = 7, filming; static uint32_t film_sum;
static void ptell(uint32_t kind, uint32_t id, const void *p, uint32_t n) { PhoneHead h = {PH_MAGIC, kind, id, n}; pthread_mutex_lock(&plm); (void)!write(pl, &h, sizeof h); for (uint32_t k = 0; k < n;) { ssize_t w = write(pl, (const char *)p + k, n - k); if (w <= 0) break; k += (uint32_t)w; } pthread_mutex_unlock(&plm); }
static void pint(uint32_t id, int32_t v) { ptell(PH_ANSWER, id, &v, 4); }
static int pget(void *p, size_t n) { size_t k = 0; while (k < n) { ssize_t r = read(pl, (char *)p + k, n - k); if (r <= 0) return 0; k += (size_t)r; } return 1; }
static void *pictures_come(void *a) { (void)a; for (uint32_t n = 1; filming; n++) { usleep(20000); int s = __builtin_ctz((unsigned)__atomic_load_n(&free_slots, __ATOMIC_SEQ_CST) | 8); if (s > 2) continue; __atomic_and_fetch(&free_slots, ~(1 << s), __ATOMIC_SEQ_CST); memset(cam_at + s * 704 * 480 * 3 / 2, (int)(n & 255), 704 * 480 * 3 / 2); uint32_t v = (uint32_t)s; ptell(PH_FRAME, cam_id, &v, 4); } return NULL; }
static void *samples_come(void *a) { uint32_t id = (uint32_t)(uintptr_t)a; int16_t b[480], v = 0; for (int i = 0; i < 100; i++) { for (int k = 0; k < 480; k++) b[k] = v++; ptell(PH_HEARD, id, b, sizeof b); usleep(10000); } return NULL; }
static void file_goes(void) {
    uint8_t *f = malloc(600000); for (uint32_t i = 0; i < 600000; i++) f[i] = (uint8_t)(i * 7 >> 3); ptell(PH_FILE, 900, "/data/in/there.bin", 18); for (uint32_t i = 0; i < 600000; i += 200000) ptell(PH_FILE_PART, 900, f + i, 200000); ptell(PH_FILE_END, 900, NULL, 0); free(f); }
static void phone_hears(PhoneHead h, uint8_t *b, size_t *got, int *bad) { size_t size = 0; pthread_t t; static uint32_t said; switch (h.kind) {
    case PH_LAND: ptell(PH_ANSWER, h.id, "", 0); file_goes(); break; case PH_VIBRATE: fprintf(stderr, "phone: vibrate %u for %u ms\n", *(uint32_t *)b, ((uint32_t *)b)[1]); break; case PH_LIGHT: fprintf(stderr, "phone: light %u\n", *(uint32_t *)b); break; case PH_TORCH: pint(h.id, *(float *)b > 0.4f ? 0 : -1); break;
    case PH_SENSORS: { struct { int type; float r[3]; int min, max; } s = {1, {78, .1f, .1f}, 10000, 200000}; ptell(PH_ANSWER, h.id, &s, sizeof s); break; }
    case PH_SENSOR: if (*(uint32_t *)b == 2) for (int i = 0; i < 5; i++) { struct { int type, acc; int64_t t; uint32_t n; float v[6]; } e = {1, 3, 0, 3, {1, 2, 9.8f}}; ptell(PH_SENSED, 0, &e, sizeof e); } break;
    case PH_CAMERAS: { int32_t c[86] = {0, 0, 90, 1, -20, 20, 640, 480}; c[12] = 1; c[13] = 640; c[14] = 480; c[61] = 1; c[62] = 640; c[63] = 480; ptell(PH_ANSWER, h.id, c, sizeof c); break; }
    case PH_CAMERA: { PhoneCamera c; memcpy(&c, b + 8, sizeof c); cam_id = *(uint32_t *)b; cam_at = dm_shared(c.memory, &size); if (!cam_at || size < c.room) { c.err = -12; } else { c.w = 640; c.h = 480; c.pw = 640; c.ph = 480; c.stride = 704; c.slots = 3; c.frame = 704 * 480 * 3 / 2; c.at = c.frame * 3; } ptell(PH_ANSWER, h.id, &c, sizeof c); if (!c.err) { filming = 1; pthread_create(&t, NULL, pictures_come, NULL); pthread_detach(t); } break; }
    case PH_CAMERA_SHOT: { PhonePhoto p = {((uint32_t *)b)[10], 100000, 0, 0, 640, 480, 0, 0}; memset(cam_at + 704 * 480 * 3 / 2 * 3, 0x5a, p.len); shots++; ptell(PH_PHOTO, h.id, &p, sizeof p); break; }
    case PH_CAMERA_SHUT: filming = 0; usleep(50000); pint(h.id, 0); break; case PH_FRAME: __atomic_or_fetch(&free_slots, 1 << *(uint32_t *)b, __ATOMIC_SEQ_CST); break;
    case PH_MIC: pint(h.id, 0); pthread_create(&t, NULL, samples_come, (void *)(uintptr_t)((uint32_t *)b)[3]); pthread_detach(t); break;
    case PH_VIDEO: { PhoneVideo v; memcpy(&v, b, sizeof v); film_at = dm_shared(v.memory, &size); pint(h.id, film_at && size >= v.room ? 0 : -1); break; } case PH_VIDEO_SHUT: pint(h.id, 0); break;
    case PH_VIDEO_DO: { uint32_t *m = (uint32_t *)(b + 8); /* VMsg: op 0, size 6, uv 8, w 10 h 11 stride 12 status 13 */ if (m[0] == 1) { film_sum = 0; for (uint32_t i = 0; i < m[6]; i++) film_sum = film_sum * 31 + film_at[i]; m[13] = 0; } else if (m[0] == 2) { memcpy(film_at + (8 << 20), &film_sum, 4); memset(film_at + (8 << 20) + 4, 77, 256 * 128 * 3 / 2 - 4); m[10] = 256; m[11] = 128; m[12] = 256; m[8] = 256 * 128; m[9] = 0; m[13] = 1; } ptell(PH_ANSWER, h.id, m, 72); break; }
    case PH_ANSWER: if (h.id == 900) { fprintf(stderr, "phone: the file went in: %.*s\n", (int)h.n, b); ptell(PH_FETCH, 901, "/data/in/there.bin", 18); } break;
    case PH_FETCHED: for (uint32_t i = 0; i < h.n; i++) if (b[i] != (uint8_t)((*got + i) * 7 >> 3)) *bad = 1; *got += h.n; if (!h.n && !said++) fprintf(stderr, "phone: the file came back: %zu bytes, %s\n", *got, *bad || *got != 600000 ? "BAD" : "good"); break; default: break; } }
static void *phone_plays(void *a) { struct sockaddr_un u = {.sun_family = AF_UNIX}; snprintf(u.sun_path, sizeof u.sun_path, "%s", (char *)a); for (;;) { pl = socket(AF_UNIX, SOCK_STREAM, 0); if (!connect(pl, (struct sockaddr *)&u, sizeof u)) break; close(pl); usleep(100000); }
    PhoneHead h; static uint8_t b[PH_MOST]; size_t got = 0; int bad = 0; while (pget(&h, sizeof h) && h.magic == PH_MAGIC && h.n <= PH_MOST && (!h.n || pget(b, h.n))) phone_hears(h, b, &got, &bad); return NULL; }

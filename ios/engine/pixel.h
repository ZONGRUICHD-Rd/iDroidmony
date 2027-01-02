// pixel.h: a shader that reads the pixel it draws over. HarmonyOS paints icons that way: triangle over triangle, each adding to what is there (drivers/vulkan/icd.cc, "fetchers"). Its own chip keeps their order.
// MoltenVK makes an ordinary look into a texture of it. What is drawn at that moment is still in the chip's own small memory, so that look finds what was there before: icons come out in pieces or not at all. And each time HarmonyOS asks
// for the order, MoltenVK ends the pass and begins another: the whole picture goes out to memory and back. Apple's chips can do what is wanted by themselves ("programmable blending"): a function's argument [[color(n)]] is the pixel, in order.
// Two halves: pixel_mark gives such an input a name that says which of the targets it is (SPIR-V, before MoltenVK), pixel_fetch finds the name in the text for Metal and makes the argument of it (after MoltenVK). Both give NULL if there is nothing
// to do, or something they do not know. Tested by ios/test/pixel.c and ios/test/pixel.m.
#pragma once
#include <ctype.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/// `map`: four bits for each input attachment index, 0 or the target it is, plus one.
static inline uint32_t *pixel_mark(const uint32_t *w, size_t n, uint32_t map, size_t *words) {
    if (!map || n < 5 || w[0] != 0x07230203 || w[3] > 1 << 22) return NULL; uint8_t *k = calloc(w[3], 1); /* 1: a picture of this kind, 2: what points to one, 3: such an input, 16...: its index */ uint8_t *index = calloc(w[3], 1); if (!k || !index) { free(k), free(index); return NULL; }
    size_t names = 0; bool any = false, ok = true;
    for (size_t at = 5; at < n && ok;) { const uint32_t len = w[at] >> 16, op = w[at] & 0xffff, *a = w + at; if (!len || len > n - at) { ok = false; break; }
        if ((op >= 2 && op <= 7) || op == 15 || op == 16 || op == 331) names = at + len; // behind the last of these there may be names
        else if (op == 71 && len >= 4 && a[2] == 43 && a[1] < w[3]) index[a[1]] = a[3] < 8 ? (uint8_t)(a[3] + 1) : 0;
        else if (op == 25 && len >= 9 && a[1] < w[3] && a[3] == 6) k[a[1]] = 1; else if (op == 32 && len == 4 && a[1] < w[3] && a[3] < w[3] && k[a[3]] == 1) k[a[1]] = 2;
        else if (op == 59 && len >= 4 && a[1] < w[3] && a[2] < w[3] && k[a[1]] == 2 && index[a[2]] && map >> 4 * (index[a[2]] - 1) & 15) { k[a[2]] = 3; any = true; }
        else if (op == 54) break; at += len; } // the functions begin
    uint32_t *o = ok && any && names ? malloc((n + 5 * 8 * 4) * 4) : NULL; size_t to = 0; if (o) { memcpy(o, w, 20); to = 5; unsigned put = 0; uint32_t seen = 0;
        for (size_t at = 5; at < n;) { const uint32_t len = w[at] >> 16; if (at == names) for (uint32_t i = 0; i < w[3] && put < 32; i++) if (k[i] == 3) { const uint32_t t = (map >> 4 * (index[i] - 1) & 15) - 1; if (seen >> t & 1) { free(o); o = NULL; goto out; } /* the same one twice: two names would be needed */ seen |= 1u << t; put++; char s[12] = {0}; snprintf(s, sizeof s, "dmPixel%u", t); o[to] = 5u << 16 | 5; o[to + 1] = i; memcpy(o + to + 2, s, 12); to += 5; }
            if (!((w[at] & 0xffff) == 5 && len > 1 && w[at + 1] < w[3] && k[w[at + 1]] == 3)) { memcpy(o + to, w + at, len * 4); to += len; } at += len; } }
out: free(k); free(index); if (o) *words = to; return o;
}

// ---- the text for Metal ----
typedef struct { char *s; size_t n, room; bool bad; } PixelText;
static inline void pixel_put(PixelText *t, const char *s, size_t n) { if (t->bad) return; if (t->n + n + 1 > t->room) { size_t r = (t->n + n + 1) * 2; char *p = realloc(t->s, r); if (!p) { t->bad = true; return; } t->s = p; t->room = r; } memcpy(t->s + t->n, s, n); t->n += n; t->s[t->n] = 0; }
static inline void pixel_say(PixelText *t, const char *s) { pixel_put(t, s, strlen(s)); }
static inline bool pixel_word(char c) { return isalnum((unsigned char)c) || c == '_'; }
static inline int pixel_name(const char *p) { return !strncmp(p, "dmPixel", 7) && p[7] >= '0' && p[7] <= '7' && !pixel_word(p[8]) ? p[7] - '0' : -1; }
/// The type that the function gives to target t, "" if none.
static inline void pixel_type(const char *s, int t, char out[24]) {
    char w[24]; snprintf(w, sizeof w, "[[color(%d)", t); out[0] = 0; const char *p = strstr(s, w); if (!p) return; while (p > s && p[-1] == ' ') p--; while (p > s && pixel_word(p[-1])) p--; while (p > s && p[-1] == ' ') p--; const char *e = p; while (p > s && pixel_word(p[-1])) p--; if (e - p > 0 && e - p < 24) { memcpy(out, p, (size_t)(e - p)); out[e - p] = 0; } }
static inline char *pixel_fetch(const char *s) {
    if (!strstr(s, "dmPixel")) return NULL; const char *f = s, *open = NULL, *shut = NULL, *body = NULL;
    while ((f = strstr(f, "fragment "))) { if (f == s || f[-1] == '\n' || f[-1] == ' ') { const char *line = strchr(f, '\n'); open = strchr(f, '('); if (open && line && open < line) break; } f++; open = NULL; } if (!open) return NULL;
    int deep = 0; for (const char *p = open; *p; p++) { if (*p == '(') deep++; else if (*p == ')' && !--deep) { shut = p; break; } } if (!shut || !(body = strchr(shut, '{'))) return NULL;
    char of[8][24] = {{0}}; bool there[8] = {false}; PixelText o = {0}; const char *begin = strstr(s, "using namespace metal;"); if (!begin) return NULL; begin += 22;
    for (const char *p = s; *p;) {
        if (p == begin) pixel_say(&o, "\n\ntemplate<typename T> inline vec<T, 4> dmWide(T v) { return vec<T, 4>(v, T(0), T(0), T(1)); }\ntemplate<typename T> inline vec<T, 4> dmWide(vec<T, 2> v) { return vec<T, 4>(v, T(0), T(1)); }\ntemplate<typename T> inline vec<T, 4> dmWide(vec<T, 3> v) { return vec<T, 4>(v, T(1)); }\ntemplate<typename T> inline vec<T, 4> dmWide(vec<T, 4> v) { return v; }\n"
            "template<typename T> struct dmRead { vec<T, 4> v; vec<T, 4> read(uint2) const { return v; } vec<T, 4> read(uint2, uint) const { return v; } vec<T, 4> read(uint2, uint, uint) const { return v; } };\n");
        if (p == shut) for (int t = 0; t < 8; t++) { char w[24]; snprintf(w, sizeof w, ".dmPixel%d", t); if (there[t] || !strstr(s, w)) continue; char y[24], a[80]; pixel_type(s, t, y); if (!of[t][0]) { o.bad = true; break; } snprintf(a, sizeof a, ", %s%s dmPixel%d_in [[color(%d)]]", y[0] ? y : of[t], y[0] ? "" : "4", t, t); pixel_say(&o, a); there[t] = true; }
        if (p == body) { pixel_say(&o, "{"); for (int t = 0; t < 8; t++) if (there[t]) { char a[160]; snprintf(a, sizeof a, "\n    const dmRead<%s> dmPixel%d = { vec<%s, 4>(dmWide(dmPixel%d_in)) };", of[t], t, of[t], t); pixel_say(&o, a); } p++; continue; }
        const bool fresh = p == s || !pixel_word(p[-1]);
        if (fresh && !strncmp(p, "texture2d", 9)) { // texture2d..<ELEMENT..> NAME, perhaps with & after it
            const char *a = strchr(p, '<'), *b = a ? strchr(a, '>') : NULL; const char *q = b ? b + 1 : NULL; const bool by = q && *q == '&'; if (by) q++; while (q && *q == ' ') q++; const char *e = q; while (e && pixel_word(*e)) e++;
            if (q && e > q && b - a < 24) { char el[24] = {0}, nm[64] = {0}; size_t k = 0; for (const char *c = a + 1; c < b && pixel_word(*c); c++) el[k++] = *c; if (e - q < 60) memcpy(nm, q, (size_t)(e - q)); const int t = pixel_name(q); char use[128]; snprintf(use, sizeof use, "%s.read(uint2(gl_FragCoord.xy)", nm);
                if (t >= 0) snprintf(of[t], sizeof of[t], "%s", el);
                if (t >= 0 && !strncmp(e, " [[texture(", 11) && p > open && p < shut) { const char *z = strstr(e, "]]"); if (!z) { o.bad = true; break; } char y[24], w[80]; pixel_type(s, t, y); snprintf(w, sizeof w, "%s%s dmPixel%d_in [[color(%d)]]", y[0] ? y : el, y[0] ? "" : "4", t, t); pixel_say(&o, w); there[t] = true; p = z + 2; continue; }
                if ((t >= 0 || (nm[0] && strstr(s, use))) && p < f && strncmp(e, " [[", 3)) { if (by && o.n >= 9 && !strcmp(o.s + o.n - 9, "constant ")) o.n -= 9, o.s[o.n] = 0; char w[128]; snprintf(w, sizeof w, "dmRead<%s> %s", el, nm); pixel_say(&o, w); p = e; continue; } } }
        if (fresh && !strncmp(p, "spvDescriptorSet", 16)) { const char *q = p + 16; while (isdigit((unsigned char)*q)) q++; if (*q == '.' && pixel_name(q + 1) >= 0) { p = q + 1; continue; } }
        pixel_put(&o, p++, 1);
    }
    bool any = false; for (int t = 0; t < 8; t++) any |= there[t]; if (o.bad || !any) { free(o.s); return NULL; } return o.s;
}

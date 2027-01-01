// mend.h: two mistakes of MoltenVK in the texts that it writes for Metal, put right before Metal sees them, and a shader that is not needed. Zink may draw with a vertex shader in front of a geometry shader, which MoltenVK turns into
// an object and a mesh function; where such a shader looks at an array of buffers, the text does not compile. Gives NULL if there is nothing to do. Tested by ios/test/mend.c.
//   1. "constant uint* NAMEBufferSize = &..." is a pointer, but the checks of the bounds say "(NAMEBufferSize / 4u)". Right for an array of one buffer: NAMEBufferSize[0]. Longer arrays are left as they are.
//   2. The function's arguments are NAME_0, NAME_1, ..., but the call inside it says NAME.
#pragma once
#include <ctype.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char *s; size_t n, room; bool bad; } MendText;
static inline void mend_put(MendText *t, const char *s, size_t n) {
    if (t->bad) return;
    if (t->n + n + 1 > t->room) { size_t r = (t->n + n + 1) * 2; char *p = realloc(t->s, r); if (!p) { t->bad = true; return; } t->s = p; t->room = r; }
    memcpy(t->s + t->n, s, n); t->n += n; t->s[t->n] = 0;
}
static inline bool mend_word(char c) { return isalnum((unsigned char)c) || c == '_'; }
/// Whether the array NAME is made of one buffer: "NAME[] = { NAME_0, };"
static inline bool mend_single(const char *s, const char *name) {
    char w[160]; snprintf(w, sizeof w, " %s[] =", name); const char *p = strstr(s, w); if (!p || !(p = strchr(p, '{'))) return false;
    const char *e = strchr(p, '}'); int n = 0; for (; e && p < e; p++) n += *p == ','; return n == 1;
}
static inline bool mend_argument(const char *s, const char *name) { char w[256]; snprintf(w, sizeof w, " %s [[buffer(", name); return strstr(s, w); }

/// Whether a geometry shader (SPIR-V) only turns triangles round. Zink, which draws OpenGL with Vulkan, puts such a one behind the vertex shader where the last corner of a triangle is to give the colour of a flat one:
/// Metal takes the first. What a browser draws that way has the same colour at all three, and a geometry shader makes the chip work in another, slower way, that phones before the iPhone 12 do not know. vkr_pipeline.c
/// leaves it out. It has to be Zink's (the name), three corners in and out, the same places in and out, no buffer or picture, and no calculation with fractions.
static inline bool mend_turns(const uint32_t *w, size_t n) {
    if (n < 5 || w[0] != 0x07230203 || w[3] > 1 << 20) return false;
    bool geometry = false, name = false, three = false, in = false, out = false, bad = false; uint64_t place[2] = {0, 0}; int8_t *at = malloc(w[3]); if (!at) return false; memset(at, -1, w[3]);
    for (size_t i = 5; i < n && !bad;) {
        const uint32_t len = w[i] >> 16, op = w[i] & 0xffff, *a = w + i; if (!len || len > n - i) { bad = true; break; }
        if (op == 15 && len > 1) geometry = a[1] == 3; // OpEntryPoint
        else if (op == 16 && len > 2) { if (a[2] == 22) in = true; else if (a[2] == 29) out = true; else if (a[2] == 26) three = len > 3 && a[3] == 3; else if (a[2] == 0) bad = len < 4 || a[3] != 1; else if (a[2] == 11) bad = true; } // OpExecutionMode
        else if (op == 5 && len > 2) { char t[64]; size_t k = (len - 2) * 4; if (k > sizeof t - 1) k = sizeof t - 1; memcpy(t, a + 2, k); t[k] = 0; if (strstr(t, "tmp_primverts")) name = true; } // OpName
        else if (op == 71 && len > 3 && a[2] == 30 && a[1] < w[3]) { if (a[3] < 64) at[a[1]] = (int8_t)a[3]; else bad = true; } // OpDecorate Location
        else if (op == 59 && len > 3 && a[2] < w[3]) { const uint32_t c = a[3]; if (c == 1 || c == 3) { if (at[a[2]] >= 0) place[c == 3] |= 1ull << at[a[2]]; } else bad = c != 6 && c != 7 && c != 9; } // OpVariable
        else if ((op >= 86 && op <= 114 && op != 113) || op == 12 || op == 79 || op == 127 || op == 129 || op == 131 || op == 133 || op == 136 || (op >= 140 && op <= 148) || (op >= 180 && op <= 191) || (op >= 227 && op <= 242)) bad = true;
        i += len;
    }
    free(at); return !bad && geometry && name && three && in && out && place[0] == place[1];
}

static inline char *mend_text(const char *s) {
    const char *call = strstr(s, "[[object]]"); if (!call && !strstr(s, "BufferSize = &")) return NULL;
    MendText o = {0}; bool any = false; const char *main0 = call ? strstr(call, "= main0(") : NULL, *shut = main0 ? strchr(main0, ';') : NULL;
    for (const char *p = s; *p;) {
        if ((p == s || !mend_word(p[-1])) && mend_word(*p)) {
            const char *e = p; while (mend_word(*e)) e++; const size_t n = (size_t)(e - p); char name[128], w[192];
            if (n > 10 && n < sizeof name && !memcmp(e - 10, "BufferSize", 10) && !strncmp(e, " / ", 3)) {
                memcpy(name, p, n); name[n] = 0; snprintf(w, sizeof w, "constant uint* %s = &", name); const bool pointer = strstr(s, w); name[n - 10] = 0;
                if (pointer && mend_single(s, name)) { mend_put(&o, p, n); mend_put(&o, "[0]", 3); p = e; any = true; continue; }
            } else if (main0 && p > main0 && p < shut && n < sizeof name - 4) {
                memcpy(name, p, n); name[n] = 0; snprintf(w, sizeof w, "%s_0", name);
                if (!mend_argument(call, name) && mend_argument(call, w)) {
                    for (int i = 0; i < 64; i++) { snprintf(w, sizeof w, "%s_%d", name, i); if (!mend_argument(call, w)) break; if (i) mend_put(&o, ", ", 2); mend_put(&o, w, strlen(w)); }
                    p = e; any = true; continue;
                }
            }
            mend_put(&o, p, n); p = e; continue;
        }
        mend_put(&o, p++, 1);
    }
    if (o.bad || !any) { free(o.s); return NULL; } return o.s;
}

// mend.h: two mistakes of MoltenVK in the texts that it writes for Metal, put right before Metal sees them. HarmonyOS' browser draws with a vertex shader in front of a geometry shader, which MoltenVK turns into
// an object and a mesh function; where such a shader looks at an array of buffers, the text does not compile, and the browser ended. Gives NULL if there is nothing to do. Tested by ios/test/mend.c.
//   1. "constant uint* NAMEBufferSize = &..." is a pointer, but the checks of the bounds say "(NAMEBufferSize / 4u)". Right for an array of one buffer: NAMEBufferSize[0]. Longer arrays are left as they are.
//   2. The function's arguments are NAME_0, NAME_1, ..., but the call inside it says NAME.
#pragma once
#include <ctype.h>
#include <stdbool.h>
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
static inline bool mend_argument(const char *s, const char *name) { char w[160]; snprintf(w, sizeof w, " %s [[buffer(", name); return strstr(s, w); }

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

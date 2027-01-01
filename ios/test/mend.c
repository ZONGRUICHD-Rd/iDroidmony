// mend.c: cc -o mend ios/test/mend.c && ./mend [A TEXT FOR METAL]: what ios/engine/mend.h makes of a text; without one, of small ones whose answer is known
#include "../engine/mend.h"
static int bad; static void is(const char *in, const char *out) { char *m = mend_text(in); if (out ? !m || strcmp(m, out) : !!m) { bad++; printf("WRONG\n%s\n->\n%s\n", in, m ? m : "(nothing)"); } free(m); }
int main(int n, char **a) {
    if (n > 1) { FILE *f = fopen(a[1], "rb"); static char b[1 << 20]; b[fread(b, 1, sizeof b - 1, f)] = 0; fclose(f); char *m = mend_text(b); puts(m ? m : b); return !m; }
    is("constant U* u[] =\n{\n u_0,\n};\nconstant uint* uBufferSize = &k[1];\nx < (uBufferSize / 4u);", "constant U* u[] =\n{\n u_0,\n};\nconstant uint* uBufferSize = &k[1];\nx < (uBufferSize[0] / 4u);");
    is("constant U* u[] =\n{\n u_0,\n u_1,\n};\nconstant uint* uBufferSize = &k[1];\nx < (uBufferSize / 4u);", NULL);
    is("constant uint& uBufferSize = k[1];\nx < (uBufferSize / 4u);", NULL);
    is("[[object]] void main0(constant uint* k [[buffer(2)]], constant U* u_0 [[buffer(0)]], constant U* u_1 [[buffer(1)]])\n{ p = main0(\n in\n , k\n , u\n ); u; }", "[[object]] void main0(constant uint* k [[buffer(2)]], constant U* u_0 [[buffer(0)]], constant U* u_1 [[buffer(1)]])\n{ p = main0(\n in\n , k\n , u_0, u_1\n ); u; }");
    is("[[object]] void main0(constant U* u [[buffer(0)]])\n{ p = main0(\n in\n , u\n ); }", NULL); is("kernel void main0() { }", NULL);
    puts(bad ? "mend: WRONG" : "mend: good"); return bad;
}

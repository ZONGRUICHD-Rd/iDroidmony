// warm.m: shaders that HarmonyOS has used before are ready before it asks for them again.
// Metal compiles a shader when a program first wants it, 0.1 to 0.4 s for each, and a page of HarmonyOS that opens for the first time wants dozens. Which ones it wants is nearly the same every time the machine runs. So what the Vulkan driver has Metal compile
// goes to a file (the shaders' text and how the pipelines are put together, nothing that has been compiled), and at the next start all of it is compiled in the background. This stands between the driver and Metal: it takes the place of three methods. Whatever it does
// not fully know goes on to Metal as before; whatever goes wrong here only costs the head start.
// Without ARC: the methods it replaces return what the caller owns.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#include <os/lock.h>
#include <pthread/qos.h>
#include <stdatomic.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "pixel.h"
#include "mend.h"
#include "venus.h"
#if __has_feature(objc_arc)
#error "warm.m is written for manual retain and release"
#endif
typedef struct { uint8_t b[16]; } Key;
/// A text as Metal is given it, with the options that decide what comes of it.
typedef struct { Key key; uint32_t language; uint8_t fast, invariant, level, rest; } Text;
/// All that decides what a pipeline becomes; every byte that is not used is 0, for it is compared as a whole.
typedef struct {
    Key text[2]; char name[2][48]; // the function for corners, and the one for dots (or none)
    uint64_t stride[31]; uint32_t rate[31], offset[31]; uint16_t format[31]; uint8_t step[31], from[31], corner_buffer[31], dot_buffer[31];
    struct { uint32_t format; uint8_t blend, rgb_from, rgb_to, rgb_how, a_from, a_to, a_how, mask; } to[8];
    uint32_t depth, stencil, samples, amplified; uint8_t corners, coverage, one, raster, indirect, topology, tess_part, tess_scale, tess_format, tess_index, tess_step, tess_wind; uint32_t tess_most;
} Made;
enum { TEXT = 1, MADE = 2, USED = 3, START = 4, MAGIC = 0x31574d44 /* DMW1 */, FILE_MOST = 48 << 20, PIECE_MOST = 4 << 20 };
typedef struct { uint32_t what, bytes; } Head;

static os_unfair_lock mu = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary *libraries, *states; // Key -> MTLLibrary; Made -> MTLRenderPipelineState
static NSMutableSet *noted; // what is in the file already, or need not go there
static NSMutableDictionary *function_of; // the class of a library -> its own newFunctionWithName:
static int file = -1; static off_t length; static dispatch_queue_t writer; static const char KEY;
static void (*text_was)(id, SEL, NSString *, MTLCompileOptions *, MTLNewLibraryCompletionHandler), (*made_was)(id, SEL, MTLRenderPipelineDescriptor *, MTLNewRenderPipelineStateCompletionHandler);
static atomic_uint asked, ready;
static bool hooked; bool dm_warm_reads(void) { return hooked; } // from then on every text goes through pixel_fetch
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static NSData *data(const void *p, size_t n) { return [NSData dataWithBytes:p length:n]; }
static Key digest(const void *a, size_t n, const void *b, size_t k) { uint8_t d[CC_SHA256_DIGEST_LENGTH]; CC_SHA256_CTX c; CC_SHA256_Init(&c); CC_SHA256_Update(&c, a, (CC_LONG)n); if (k) CC_SHA256_Update(&c, b, (CC_LONG)k); CC_SHA256_Final(d, &c); Key r; memcpy(r.b, d, 16); return r; }
static id find(NSDictionary *d, NSData *k) { os_unfair_lock_lock(&mu); id r = [[d objectForKey:k] retain]; os_unfair_lock_unlock(&mu); return [r autorelease]; }
static void keep(NSMutableDictionary *d, NSData *k, id v) { os_unfair_lock_lock(&mu); if (![d objectForKey:k]) [d setObject:v forKey:k]; os_unfair_lock_unlock(&mu); }

// ---- the file ---- pieces one after another; one that was cut off in the middle is the end
static void put(uint32_t what, NSData *a, NSData *b, NSData *once) {
    os_unfair_lock_lock(&mu); bool known = [noted containsObject:once]; if (!known) [noted addObject:once]; os_unfair_lock_unlock(&mu); if (known) return;
    dispatch_async(writer, ^{ Head h = {what, (uint32_t)(a.length + b.length)}; if (file < 0 || length + h.bytes > FILE_MOST || h.bytes > PIECE_MOST) return; NSMutableData *d = [NSMutableData dataWithBytes:&h length:sizeof h]; [d appendData:a]; if (b) [d appendData:b];
        if (pwrite(file, d.bytes, d.length, length) == (ssize_t)d.length) length += (off_t)d.length; else { close(file); file = -1; } });
}
static NSData *tag(char c, const void *p, size_t n) { NSMutableData *d = [NSMutableData dataWithBytes:&c length:1]; Key k = digest(p, n, NULL, 0); [d appendBytes:&k length:sizeof k]; return d; }

// ---- what Metal is asked ----
static bool describe_text(NSString *s, MTLCompileOptions *o, Text *t, NSData **words) {
    memset(t, 0, sizeof *t); if (o.preprocessorMacros.count || o.libraries.count || o.libraryType != MTLLibraryTypeExecutable) return false; if (@available(iOS 16.4, macOS 13.3, *)) if (o.maxTotalThreadsPerThreadgroup) return false; if (@available(iOS 18.0, macOS 15.0, *)) if (o.enableLogging) return false;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    t->language = (uint32_t)o.languageVersion; t->fast = o ? o.fastMathEnabled : 2;
#pragma clang diagnostic pop
    if (@available(iOS 18.0, macOS 15.0, *)) if (o) t->rest = (uint8_t)(1 + o.mathMode * 8 + o.mathFloatingPointFunctions * 64);
    if (o) { t->invariant = o.preserveInvariance; if (@available(iOS 16.0, macOS 13.0, *)) t->level = (uint8_t)(1 + o.optimizationLevel); }
    NSData *w = [s dataUsingEncoding:NSUTF8StringEncoding]; if (!w.length || w.length > PIECE_MOST - 4096) return false; t->key = digest(&t->language, sizeof *t - sizeof t->key, w.bytes, w.length); *words = w; return true;
}
static MTLCompileOptions *options(const Text *t) {
    if (t->fast == 2) return nil; MTLCompileOptions *o = [[MTLCompileOptions new] autorelease]; o.languageVersion = t->language;
    if (@available(iOS 18.0, macOS 15.0, *)) { if (t->rest) { o.mathMode = (t->rest - 1) >> 3 & 7; o.mathFloatingPointFunctions = (t->rest - 1) >> 6; } }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    else o.fastMathEnabled = t->fast;
#pragma clang diagnostic pop
    o.preserveInvariance = t->invariant; if (@available(iOS 16.0, macOS 13.0, *)) if (t->level) o.optimizationLevel = t->level - 1; return o;
}
/// Which text a function comes from and its name are at the function, if the library has got a key.
static bool describe_function(id<MTLFunction> f, Made *m, int i) { NSData *k = objc_getAssociatedObject(f, &KEY); const char *n = f.name.UTF8String; if (k.length != sizeof(Key) || !n || strlen(n) >= sizeof m->name[i]) return false; memcpy(&m->text[i], k.bytes, sizeof(Key)); strcpy(m->name[i], n); return true; }
static bool describe(MTLRenderPipelineDescriptor *d, Made *m) {
    memset(m, 0, sizeof *m); if (!d.vertexFunction || !describe_function(d.vertexFunction, m, 0) || (d.fragmentFunction && !describe_function(d.fragmentFunction, m, 1))) return false;
    if (d.binaryArchives.count) return false; if (@available(iOS 15.0, macOS 12.0, *)) if (d.vertexPreloadedLibraries.count || d.fragmentPreloadedLibraries.count || d.vertexLinkedFunctions.functions.count || d.fragmentLinkedFunctions.functions.count || d.vertexLinkedFunctions.privateFunctions.count || d.fragmentLinkedFunctions.privateFunctions.count || d.supportAddingVertexBinaryFunctions || d.supportAddingFragmentBinaryFunctions) return false;
    if (@available(iOS 18.0, macOS 15.0, *)) if (d.shaderValidation != MTLShaderValidationDefault) return false;
    MTLVertexDescriptor *v = d.vertexDescriptor; m->corners = v != nil;
    for (int i = 0; i < 31; i++) { if (v) { MTLVertexBufferLayoutDescriptor *l = v.layouts[i]; MTLVertexAttributeDescriptor *a = v.attributes[i]; m->stride[i] = l.stride; m->rate[i] = (uint32_t)l.stepRate; m->step[i] = (uint8_t)l.stepFunction; m->format[i] = (uint16_t)a.format; if (a.format) { m->offset[i] = (uint32_t)a.offset; m->from[i] = (uint8_t)a.bufferIndex; } }
        m->corner_buffer[i] = (uint8_t)d.vertexBuffers[i].mutability; m->dot_buffer[i] = (uint8_t)d.fragmentBuffers[i].mutability; }
    for (int i = 0; i < 8; i++) { MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i]; if (!c.pixelFormat) continue; m->to[i].format = (uint32_t)c.pixelFormat; m->to[i].mask = (uint8_t)c.writeMask; if (!(m->to[i].blend = c.blendingEnabled)) continue;
        m->to[i].rgb_from = (uint8_t)c.sourceRGBBlendFactor; m->to[i].rgb_to = (uint8_t)c.destinationRGBBlendFactor; m->to[i].rgb_how = (uint8_t)c.rgbBlendOperation; m->to[i].a_from = (uint8_t)c.sourceAlphaBlendFactor; m->to[i].a_to = (uint8_t)c.destinationAlphaBlendFactor; m->to[i].a_how = (uint8_t)c.alphaBlendOperation; }
    m->depth = (uint32_t)d.depthAttachmentPixelFormat; m->stencil = (uint32_t)d.stencilAttachmentPixelFormat; m->samples = (uint32_t)d.rasterSampleCount; m->amplified = (uint32_t)d.maxVertexAmplificationCount; m->coverage = d.alphaToCoverageEnabled; m->one = d.alphaToOneEnabled; m->raster = d.rasterizationEnabled; m->indirect = d.supportIndirectCommandBuffers; m->topology = (uint8_t)d.inputPrimitiveTopology;
    m->tess_part = (uint8_t)d.tessellationPartitionMode; m->tess_scale = d.tessellationFactorScaleEnabled; m->tess_format = (uint8_t)d.tessellationFactorFormat; m->tess_index = (uint8_t)d.tessellationControlPointIndexType; m->tess_step = (uint8_t)d.tessellationFactorStepFunction; m->tess_wind = (uint8_t)d.tessellationOutputWindingOrder; m->tess_most = (uint32_t)d.maxTessellationFactor; return true;
}
static MTLRenderPipelineDescriptor *descriptor(const Made *m, id<MTLFunction> corner, id<MTLFunction> dot) {
    MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor new] autorelease]; d.vertexFunction = corner; d.fragmentFunction = dot; MTLVertexDescriptor *v = m->corners ? [MTLVertexDescriptor vertexDescriptor] : nil;
    for (int i = 0; i < 31; i++) { if (v) { MTLVertexBufferLayoutDescriptor *l = v.layouts[i]; l.stepFunction = m->step[i]; l.stepRate = m->rate[i]; l.stride = m->stride[i]; if (m->format[i]) { MTLVertexAttributeDescriptor *a = v.attributes[i]; a.format = m->format[i]; a.offset = m->offset[i]; a.bufferIndex = m->from[i]; } }
        if (m->corner_buffer[i]) d.vertexBuffers[i].mutability = m->corner_buffer[i]; if (m->dot_buffer[i]) d.fragmentBuffers[i].mutability = m->dot_buffer[i]; }
    if (v) d.vertexDescriptor = v;
    for (int i = 0; i < 8; i++) if (m->to[i].format) { MTLRenderPipelineColorAttachmentDescriptor *c = d.colorAttachments[i]; c.pixelFormat = m->to[i].format; c.writeMask = m->to[i].mask; if (!m->to[i].blend) continue; c.blendingEnabled = YES;
        c.sourceRGBBlendFactor = m->to[i].rgb_from; c.destinationRGBBlendFactor = m->to[i].rgb_to; c.rgbBlendOperation = m->to[i].rgb_how; c.sourceAlphaBlendFactor = m->to[i].a_from; c.destinationAlphaBlendFactor = m->to[i].a_to; c.alphaBlendOperation = m->to[i].a_how; }
    d.depthAttachmentPixelFormat = m->depth; d.stencilAttachmentPixelFormat = m->stencil; d.rasterSampleCount = m->samples; d.maxVertexAmplificationCount = m->amplified; d.alphaToCoverageEnabled = m->coverage; d.alphaToOneEnabled = m->one; d.rasterizationEnabled = m->raster; d.supportIndirectCommandBuffers = m->indirect; d.inputPrimitiveTopology = m->topology;
    d.tessellationPartitionMode = m->tess_part; d.tessellationFactorScaleEnabled = m->tess_scale; d.tessellationFactorFormat = m->tess_format; d.tessellationControlPointIndexType = m->tess_index; d.tessellationFactorStepFunction = m->tess_step; d.tessellationOutputWindingOrder = m->tess_wind; d.maxTessellationFactor = m->tess_most; return d;
}

// ---- between the driver and Metal ----
static id<MTLFunction> function(id self, SEL s, NSString *name) { // the caller owns what it gets
    os_unfair_lock_lock(&mu); id (*was)(id, SEL, NSString *) = NULL; for (Class k = object_getClass(self); k && !was; k = class_getSuperclass(k)) was = [[function_of objectForKey:(id)k] pointerValue]; os_unfair_lock_unlock(&mu); if (!was) return nil; id f = was(self, s, name); NSData *k = f ? objc_getAssociatedObject(self, &KEY) : nil; if (k) objc_setAssociatedObject(f, &KEY, k, OBJC_ASSOCIATION_RETAIN); return f;
}
static void know(id<MTLLibrary> l, NSData *key) { // its functions will say where they come from
    objc_setAssociatedObject(l, &KEY, key, OBJC_ASSOCIATION_RETAIN); Class c = object_getClass(l); SEL s = @selector(newFunctionWithName:);
    os_unfair_lock_lock(&mu); if (![function_of objectForKey:(id)c]) { Method m = class_getInstanceMethod(c, s); IMP orig = m ? method_getImplementation(m) : NULL; if (orig && orig != (IMP)function) { [function_of setObject:[NSValue valueWithPointer:orig] forKey:(id<NSCopying>)c]; class_replaceMethod(c, s, (IMP)function, method_getTypeEncoding(m)); } } os_unfair_lock_unlock(&mu);
}
static void text(id self, SEL s, NSString *source, MTLCompileOptions *o, MTLNewLibraryCompletionHandler done) {
    @autoreleasepool { char *right = source ? mend_text(source.UTF8String) : NULL; if (right) { NSString *w = [NSString stringWithUTF8String:right]; free(right); if (w) source = w; static atomic_uint n; if (!atomic_fetch_add(&n, 1)) fprintf(stderr, "shaders: a text of MoltenVK put right (mend.h)\n"); }
        if (source && done) { MTLNewLibraryCompletionHandler then = [[done copy] autorelease]; NSString *w = source; done = [[^(id<MTLLibrary> l, NSError *no) { static atomic_uint n; if (!l && atomic_fetch_add(&n, 1) < 2) fprintf(stderr, "shaders: this text is not good for Metal:\n%.24000s\nshaders: end of the text\n", w.UTF8String); then(l, no); } copy] autorelease]; } // MoltenVK tells the error, but not the whole text
        char *own = source && done && hooked ? pixel_fetch(source.UTF8String) : NULL; if (own) { NSString *w = [NSString stringWithUTF8String:own], *was = source; free(own); if (w) { source = w; MTLNewLibraryCompletionHandler then = [[done copy] autorelease]; done = [[^(id<MTLLibrary> l, NSError *no) { if (l) { then(l, nil); return; } fprintf(stderr, "shaders: not with the pixel at hand: %s\n", no.localizedDescription.UTF8String); text_was(self, s, was, o, then); } copy] autorelease]; } static atomic_uint n; if (!atomic_fetch_add(&n, 1)) fprintf(stderr, "shaders: the first that takes the pixel under it straight from the chip\n"); }
        Text t; NSData *words; if (!source || !done || !describe_text(source, o, &t, &words)) { text_was(self, s, source, o, done); return; }
        NSData *k = data(&t.key, sizeof t.key), *how = data(&t, sizeof t); id l = find(libraries, k); put(TEXT, how, words, k);
        // Never at once: the driver holds the lock that its handler wants
        if (l) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ done(l, nil); }); return; }
        text_was(self, s, source, o, ^(id<MTLLibrary> made, NSError *no) { if (made) { know(made, k); keep(libraries, k, made); } done(made, no); }); }
}
static void made(id self, SEL s, MTLRenderPipelineDescriptor *d, MTLNewRenderPipelineStateCompletionHandler done) {
    @autoreleasepool { Made m; if (!d || !done || !describe(d, &m)) { made_was(self, s, d, done); return; }
        NSData *k = data(&m, sizeof m); id p = find(states, k); put(MADE, k, nil, tag('m', &m, sizeof m)); Key u = digest(&m, sizeof m, NULL, 0); put(USED, data(&u, sizeof u), nil, tag('u', &m, sizeof m));
        static _Atomic double said; double t = now(), was = atomic_load(&said); if (p) atomic_fetch_add(&ready, 1); atomic_fetch_add(&asked, 1); if (t - was > 10 && atomic_compare_exchange_strong(&said, &was, t)) fprintf(stderr, "shaders: %u of %u pipelines were ready when they were wanted\n", atomic_load(&ready), atomic_load(&asked));
        if (p) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{ done(p, nil); }); return; }
        made_was(self, s, d, ^(id<MTLRenderPipelineState> r, NSError *no) { if (r) keep(states, k, r); done(r, no); }); }
}

// ---- the head start ----
/// `texts`: Key -> {Text, words}; `list`: what to make, the most used first
static void warm(id<MTLDevice> dev, NSDictionary *texts, NSArray *list, NSString *mark) {
    __block atomic_uint next = 0, good = 0; __block atomic_uint *n = &next, *g = &good; const double t0 = now(); dispatch_group_t all = dispatch_group_create(); dispatch_queue_t q = dispatch_queue_create("shaders", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_UTILITY, 0));
    for (int i = 0; i < 2; i++) dispatch_group_async(all, q, ^{ for (;;) @autoreleasepool { unsigned at = atomic_fetch_add(n, 1); if (at >= list.count) break; NSData *k = [list objectAtIndex:at]; const Made *m = k.bytes; if (find(states, k)) { atomic_fetch_add(g, 1); continue; } id<MTLFunction> f[2] = {nil, nil}; bool ok = true;
        for (int j = 0; j < 2 && ok; j++) { if (!m->name[j][0]) continue; NSData *key = data(&m->text[j], sizeof(Key)); id<MTLLibrary> l = find(libraries, key); if (!l) { NSArray *t = [texts objectForKey:key]; NSString *w = t ? [[[NSString alloc] initWithData:[t objectAtIndex:1] encoding:NSUTF8StringEncoding] autorelease] : nil; NSError *no = nil; l = w ? [[dev newLibraryWithSource:w options:options([[t objectAtIndex:0] bytes]) error:&no] autorelease] : nil; if (l) { know(l, key); keep(libraries, key, l); } }
            f[j] = [[l newFunctionWithName:[NSString stringWithUTF8String:m->name[j]]] autorelease]; ok = f[j] != nil; }
        if (!ok) continue; NSError *no = nil; id p = [[dev newRenderPipelineStateWithDescriptor:descriptor(m, f[0], f[1]) error:&no] autorelease]; if (p) { keep(states, k, p); atomic_fetch_add(g, 1); } } });
    dispatch_group_wait(all, DISPATCH_TIME_FOREVER); dispatch_release(all); dispatch_release(q); fprintf(stderr, "shaders: %u of %lu pipelines from before are ready after %.1f s\n", atomic_load(g), (unsigned long)list.count, now() - t0); unlink(mark.fileSystemRepresentation);
}
/// Reads what earlier runs have left and gives the pipelines, the most used first. What no run has used lately goes if the file has become large.
static NSArray *before(NSString *path, NSMutableDictionary *texts, unsigned most) {
    NSData *d = [NSData dataWithContentsOfFile:path]; const uint8_t *p = d.bytes; size_t n = d.length, at = 4; NSMutableDictionary *mades = [NSMutableDictionary dictionary], *uses = [NSMutableDictionary dictionary], *last = [NSMutableDictionary dictionary]; uint32_t magic = 0; int run = 0;
    if (n >= 4) memcpy(&magic, p, 4); if (magic != MAGIC) n = 0;
    while (n && at + sizeof(Head) <= n) { Head h; memcpy(&h, p + at, sizeof h); const uint8_t *b = p + at + sizeof h; if (h.bytes > PIECE_MOST || h.bytes > n - at - sizeof h) break;
        if (h.what == TEXT && h.bytes > sizeof(Text)) { Text t; memcpy(&t, b, sizeof t); Key k = digest(&t.language, sizeof t - sizeof t.key, b + sizeof t, h.bytes - sizeof t); if (memcmp(&k, &t.key, sizeof k)) break; [texts setObject:@[data(b, sizeof t), data(b + sizeof t, h.bytes - sizeof t)] forKey:data(&t.key, sizeof t.key)]; }
        else if (h.what == MADE && h.bytes == sizeof(Made)) { Key k = digest(b, h.bytes, NULL, 0); [mades setObject:data(b, h.bytes) forKey:data(&k, sizeof k)]; }
        else if (h.what == USED && h.bytes == sizeof(Key)) { NSData *k = data(b, h.bytes); [uses setObject:@([[uses objectForKey:k] intValue] + 1) forKey:k]; [last setObject:@(run) forKey:k]; } else if (h.what == START && !h.bytes) run++; else break; at += sizeof h + h.bytes; }
    NSArray *keys = [[mades allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { int x = [[uses objectForKey:a] intValue] + 4 * (run - [[last objectForKey:a] intValue] < 3), y = [[uses objectForKey:b] intValue] + 4 * (run - [[last objectForKey:b] intValue] < 3); return x > y ? NSOrderedAscending : x < y ? NSOrderedDescending : NSOrderedSame; }];
    NSMutableArray *list = [NSMutableArray array]; for (NSData *k in keys) if (list.count < most) [list addObject:[mades objectForKey:k]];
    const bool large = n > FILE_MOST * 3 / 4; if (!n || large) { // anew, with what is used
        NSMutableData *o = [NSMutableData data]; magic = MAGIC; [o appendBytes:&magic length:4]; NSMutableSet *in = [NSMutableSet set]; void (^add)(uint32_t, NSData *, NSData *) = ^(uint32_t w, NSData *a, NSData *b) { Head h = {w, (uint32_t)(a.length + b.length)}; [o appendBytes:&h length:sizeof h]; if (a) [o appendData:a]; if (b) [o appendData:b]; };
        for (NSData *k in list) { const Made *m = k.bytes; if (o.length > FILE_MOST / 2) break; for (int j = 0; j < 2; j++) { NSData *key = data(&m->text[j], sizeof(Key)); NSArray *t = [texts objectForKey:key]; if (m->name[j][0] && t && ![in containsObject:key]) { [in addObject:key]; add(TEXT, [t objectAtIndex:0], [t objectAtIndex:1]); } } add(MADE, k, nil); Key u = digest(k.bytes, k.length, NULL, 0); add(USED, data(&u, sizeof u), nil); }
        [o writeToFile:path atomically:YES]; at = o.length; [noted unionSet:in]; for (NSData *k in list) [noted addObject:tag('m', k.bytes, k.length)];
    } else { [noted addObjectsFromArray:texts.allKeys]; for (NSData *k in mades.allValues) [noted addObject:tag('m', k.bytes, k.length)]; }
    file = open(path.fileSystemRepresentation, O_RDWR | O_CLOEXEC); length = (off_t)at; if (file >= 0) { ftruncate(file, length); Head h = {START, 0}; if (pwrite(file, &h, sizeof h, length) == sizeof h) length += sizeof h; } return list;
}
void dm_warm(void) {
    static dispatch_once_t once; dispatch_once(&once, ^{ @autoreleasepool {
        id<MTLDevice> dev = [MTLCreateSystemDefaultDevice() retain]; NSString *folder = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject]; if (!dev || !folder || getenv("DM_COLD")) return;
        if (getenv("DM_WARM")) folder = [NSString stringWithUTF8String:getenv("DM_WARM")]; [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        libraries = [NSMutableDictionary new]; states = [NSMutableDictionary new]; noted = [NSMutableSet new]; function_of = [NSMutableDictionary new]; writer = dispatch_queue_create("shaders kept", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_UTILITY, 0));
        // Three starts that ended before all was made: something in there may be what ends them
        NSString *path = [folder stringByAppendingPathComponent:@"shaders.dm"], *mark = [folder stringByAppendingPathComponent:@"shaders.busy"]; NSString *m = [NSString stringWithContentsOfFile:mark encoding:NSUTF8StringEncoding error:nil]; int tries = m.intValue; if (tries >= 3) { unlink(path.fileSystemRepresentation); tries = 0; fprintf(stderr, "shaders: begun anew, three starts did not get to the end of them\n"); }
        const bool small = [NSProcessInfo processInfo].physicalMemory < 7ull << 30; NSMutableDictionary *texts = [NSMutableDictionary dictionary]; NSArray *list = before(path, texts, small ? 200 : 600);
        Class c = object_getClass(dev); SEL a = @selector(newLibraryWithSource:options:completionHandler:), b = @selector(newRenderPipelineStateWithDescriptor:completionHandler:); Method x = class_getInstanceMethod(c, a), y = class_getInstanceMethod(c, b); if (!x || !y) { fprintf(stderr, "shaders: this Metal is another one\n"); return; }
        text_was = (void *)method_getImplementation(x); made_was = (void *)method_getImplementation(y); class_replaceMethod(c, a, (IMP)text, method_getTypeEncoding(x)); class_replaceMethod(c, b, (IMP)made, method_getTypeEncoding(y)); hooked = [dev supportsFamily:MTLGPUFamilyApple4] && !getenv("DM_PLAIN"); // only Apple's own chips have the pixel at hand
        fprintf(stderr, "shaders: %lu pipelines from before, %.1f MB\n", (unsigned long)list.count, (double)length / (1 << 20)); if (!list.count) return;
        [[NSString stringWithFormat:@"%d", tries + 1] writeToFile:mark atomically:YES encoding:NSUTF8StringEncoding error:nil]; dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ @autoreleasepool { warm(dev, texts, list, mark); } });
    } });
}

#include "piki_raster.h"

#include <stdlib.h>
#include <string.h>

#define STB_IMAGE_IMPLEMENTATION
#define STBI_NO_SIMD
#include "stb_image.h"

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

#define STB_TRUETYPE_IMPLEMENTATION
#include "stb_truetype.h"

uint8_t *piki_encode_png_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    int stride_bytes,
    int *out_len
) {
    if (!rgba || width <= 0 || height <= 0 || !out_len) {
        if (out_len) *out_len = 0;
        return NULL;
    }
    unsigned char *png = stbi_write_png_to_mem(
        (const unsigned char *)rgba,
        stride_bytes,
        width,
        height,
        4,
        out_len
    );
    return (uint8_t *)png;
}

typedef struct {
    uint8_t *data;
    size_t len;
    size_t cap;
    int failed;
} PikiWriteBuf;

static void piki_write_buf_cb(void *context, void *data, int size) {
    PikiWriteBuf *buf = (PikiWriteBuf *)context;
    if (!buf || buf->failed || !data || size <= 0) return;
    size_t add = (size_t)size;
    if (buf->len + add > buf->cap) {
        size_t new_cap = buf->cap == 0 ? 4096 : buf->cap * 2;
        while (new_cap < buf->len + add) {
            new_cap *= 2;
        }
        uint8_t *next = (uint8_t *)realloc(buf->data, new_cap);
        if (!next) {
            buf->failed = 1;
            return;
        }
        buf->data = next;
        buf->cap = new_cap;
    }
    memcpy(buf->data + buf->len, data, add);
    buf->len += add;
}

uint8_t *piki_encode_jpeg_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    int stride_bytes,
    int quality,
    int *out_len
) {
    if (!rgba || width <= 0 || height <= 0 || !out_len) {
        if (out_len) *out_len = 0;
        return NULL;
    }
    if (quality < 1) quality = 1;
    if (quality > 100) quality = 100;
    int stride = stride_bytes > 0 ? stride_bytes : (width * 4);
    PikiWriteBuf buf = { NULL, 0, 0, 0 };
    int ok = stbi_write_jpg_strided_to_func(
        piki_write_buf_cb,
        &buf,
        width,
        height,
        4,
        (const void *)rgba,
        (ptrdiff_t)stride,
        quality
    );
    if (!ok || buf.failed || !buf.data || buf.len == 0) {
        free(buf.data);
        *out_len = 0;
        return NULL;
    }
    *out_len = (int)buf.len;
    return buf.data;
}

uint8_t *piki_decode_image_rgba(
    const uint8_t *data,
    int data_len,
    int *out_width,
    int *out_height
) {
    if (!data || data_len <= 0 || !out_width || !out_height) {
        return NULL;
    }
    int channels = 0;
    unsigned char *pixels = stbi_load_from_memory(
        (const unsigned char *)data,
        data_len,
        out_width,
        out_height,
        &channels,
        4
    );
    return (uint8_t *)pixels;
}

void piki_free(void *ptr) {
    free(ptr);
}

struct PikiFontHandle {
    uint8_t *owned_data;
    stbtt_fontinfo info;
};

PikiFontHandle *piki_font_create(const uint8_t *ttf_data, int ttf_len) {
    if (!ttf_data || ttf_len <= 0) return NULL;
    PikiFontHandle *handle = (PikiFontHandle *)calloc(1, sizeof(PikiFontHandle));
    if (!handle) return NULL;
    handle->owned_data = (uint8_t *)malloc((size_t)ttf_len);
    if (!handle->owned_data) {
        free(handle);
        return NULL;
    }
    memcpy(handle->owned_data, ttf_data, (size_t)ttf_len);
    int offset = stbtt_GetFontOffsetForIndex(handle->owned_data, 0);
    if (offset < 0 || !stbtt_InitFont(&handle->info, handle->owned_data, offset)) {
        free(handle->owned_data);
        free(handle);
        return NULL;
    }
    return handle;
}

void piki_font_destroy(PikiFontHandle *font) {
    if (!font) return;
    free(font->owned_data);
    free(font);
}

void piki_font_vmetrics(
    const PikiFontHandle *font,
    float pixel_height,
    float *out_ascent,
    float *out_descent,
    float *out_line_gap
) {
    if (!font) return;
    float scale = stbtt_ScaleForMappingEmToPixels(&font->info, pixel_height);
    int a = 0, d = 0, lg = 0;
    stbtt_GetFontVMetrics(&font->info, &a, &d, &lg);
    if (out_ascent) *out_ascent = (float)a * scale;
    if (out_descent) *out_descent = (float)d * scale;
    if (out_line_gap) *out_line_gap = (float)lg * scale;
}

float piki_font_measure_codepoint(
    const PikiFontHandle *font,
    float pixel_height,
    int codepoint,
    int next_codepoint
) {
    if (!font) return 0.0f;
    float scale = stbtt_ScaleForMappingEmToPixels(&font->info, pixel_height);
    int adv = 0, lsb = 0;
    stbtt_GetCodepointHMetrics(&font->info, codepoint, &adv, &lsb);
    float width = (float)adv * scale;
    if (next_codepoint != 0) {
        int kern = stbtt_GetCodepointKernAdvance(&font->info, codepoint, next_codepoint);
        width += (float)kern * scale;
    }
    return width;
}

uint8_t *piki_font_render_glyph(
    const PikiFontHandle *font,
    float pixel_height,
    int codepoint,
    int *out_w,
    int *out_h,
    int *out_xoff,
    int *out_yoff
) {
    if (!font) return NULL;
    float scale = stbtt_ScaleForMappingEmToPixels(&font->info, pixel_height);
    unsigned char *bitmap = stbtt_GetCodepointBitmap(
        &font->info,
        scale,
        scale,
        codepoint,
        out_w,
        out_h,
        out_xoff,
        out_yoff
    );
    return (uint8_t *)bitmap;
}

#ifdef __APPLE__
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>

typedef struct { double width; double height; } PikiCGSize;
typedef struct { double x; double y; double width; double height; } PikiCGRect;

typedef void *(*fn_objc_getClass)(const char *);
typedef void *(*fn_sel_registerName)(const char *);
typedef void *(*fn_objc_autoreleasePoolPush)(void);
typedef void (*fn_objc_autoreleasePoolPop)(void *);

typedef void *(*fn_msg_id_cstr)(void *, void *, const char *);
typedef void *(*fn_msg_id_id_id)(void *, void *, void *, void *);
typedef void *(*fn_msg_id_id)(void *, void *, void *);
typedef void *(*fn_msg_id_dd)(void *, void *, double, double);
typedef PikiCGSize (*fn_msg_size)(void *, void *);
typedef void *(*fn_msg_cgimage)(void *, void *, PikiCGRect *, void *, void *);

typedef void *(*fn_CGColorSpaceCreateDeviceRGB)(void);
typedef void (*fn_CGColorSpaceRelease)(void *);
typedef void *(*fn_CGBitmapContextCreate)(void *, size_t, size_t, size_t, size_t, void *, uint32_t);
typedef void (*fn_CGContextDrawImage)(void *, PikiCGRect, void *);
typedef void (*fn_CGContextRelease)(void *);
typedef size_t (*fn_CGImageGetDim)(void *);

static pthread_once_t g_sf_once = PTHREAD_ONCE_INIT;
static int g_sf_ready = 0;

static fn_objc_getClass p_objc_getClass = NULL;
static fn_sel_registerName p_sel_registerName = NULL;
static fn_objc_autoreleasePoolPush p_pool_push = NULL;
static fn_objc_autoreleasePoolPop p_pool_pop = NULL;
static void *p_objc_msgSend = NULL;

static fn_CGColorSpaceCreateDeviceRGB p_CGColorSpaceCreateDeviceRGB = NULL;
static fn_CGColorSpaceRelease p_CGColorSpaceRelease = NULL;
static fn_CGBitmapContextCreate p_CGBitmapContextCreate = NULL;
static fn_CGContextDrawImage p_CGContextDrawImage = NULL;
static fn_CGContextRelease p_CGContextRelease = NULL;
static fn_CGImageGetDim p_CGImageGetWidth = NULL;
static fn_CGImageGetDim p_CGImageGetHeight = NULL;

static void *cls_NSString = NULL;
static void *cls_NSImage = NULL;
static void *cls_NSImageSymbolConfiguration = NULL;

static void *sel_stringWithUTF8String = NULL;
static void *sel_imageWithSystemSymbolName = NULL;
static void *sel_configurationWithPointSize = NULL;
static void *sel_imageWithSymbolConfiguration = NULL;
static void *sel_size = NULL;
static void *sel_CGImageForProposedRect = NULL;

static void piki_init_sf_bridge(void) {
    void *objc_lib = dlopen("/usr/lib/libobjc.A.dylib", RTLD_LAZY | RTLD_LOCAL);
    void *appkit_lib = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY | RTLD_LOCAL);
    void *cg_lib = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY | RTLD_LOCAL);
    if (!objc_lib || !appkit_lib || !cg_lib) return;

    p_objc_getClass = (fn_objc_getClass)dlsym(objc_lib, "objc_getClass");
    p_sel_registerName = (fn_sel_registerName)dlsym(objc_lib, "sel_registerName");
    p_pool_push = (fn_objc_autoreleasePoolPush)dlsym(objc_lib, "objc_autoreleasePoolPush");
    p_pool_pop = (fn_objc_autoreleasePoolPop)dlsym(objc_lib, "objc_autoreleasePoolPop");
    p_objc_msgSend = dlsym(objc_lib, "objc_msgSend");

    p_CGColorSpaceCreateDeviceRGB = (fn_CGColorSpaceCreateDeviceRGB)dlsym(cg_lib, "CGColorSpaceCreateDeviceRGB");
    p_CGColorSpaceRelease = (fn_CGColorSpaceRelease)dlsym(cg_lib, "CGColorSpaceRelease");
    p_CGBitmapContextCreate = (fn_CGBitmapContextCreate)dlsym(cg_lib, "CGBitmapContextCreate");
    p_CGContextDrawImage = (fn_CGContextDrawImage)dlsym(cg_lib, "CGContextDrawImage");
    p_CGContextRelease = (fn_CGContextRelease)dlsym(cg_lib, "CGContextRelease");
    p_CGImageGetWidth = (fn_CGImageGetDim)dlsym(cg_lib, "CGImageGetWidth");
    p_CGImageGetHeight = (fn_CGImageGetDim)dlsym(cg_lib, "CGImageGetHeight");

    if (!p_objc_getClass || !p_sel_registerName || !p_pool_push || !p_pool_pop || !p_objc_msgSend ||
        !p_CGColorSpaceCreateDeviceRGB || !p_CGColorSpaceRelease || !p_CGBitmapContextCreate ||
        !p_CGContextDrawImage || !p_CGContextRelease || !p_CGImageGetWidth || !p_CGImageGetHeight) {
        return;
    }

    cls_NSString = p_objc_getClass("NSString");
    cls_NSImage = p_objc_getClass("NSImage");
    cls_NSImageSymbolConfiguration = p_objc_getClass("NSImageSymbolConfiguration");
    if (!cls_NSString || !cls_NSImage || !cls_NSImageSymbolConfiguration) return;

    sel_stringWithUTF8String = p_sel_registerName("stringWithUTF8String:");
    sel_imageWithSystemSymbolName = p_sel_registerName("imageWithSystemSymbolName:accessibilityDescription:");
    sel_configurationWithPointSize = p_sel_registerName("configurationWithPointSize:weight:");
    sel_imageWithSymbolConfiguration = p_sel_registerName("imageWithSymbolConfiguration:");
    sel_size = p_sel_registerName("size");
    sel_CGImageForProposedRect = p_sel_registerName("CGImageForProposedRect:context:hints:");
    g_sf_ready = 1;
}

uint8_t *piki_render_system_symbol_rgba(
    const char *symbol_name,
    double point_size,
    double scale,
    int *out_w,
    int *out_h
) {
    if (!symbol_name || symbol_name[0] == '\0' || !out_w || !out_h) return NULL;
    pthread_once(&g_sf_once, piki_init_sf_bridge);
    if (!g_sf_ready) return NULL;

    void *pool = p_pool_push();
    uint8_t *result = NULL;

    void *ns_name = ((fn_msg_id_cstr)p_objc_msgSend)(cls_NSString, sel_stringWithUTF8String, symbol_name);
    if (ns_name) {
        void *base_img = ((fn_msg_id_id_id)p_objc_msgSend)(cls_NSImage, sel_imageWithSystemSymbolName, ns_name, NULL);
        if (base_img) {
            void *cfg = ((fn_msg_id_dd)p_objc_msgSend)(cls_NSImageSymbolConfiguration, sel_configurationWithPointSize, point_size, 0.0);
            void *img = cfg ? ((fn_msg_id_id)p_objc_msgSend)(base_img, sel_imageWithSymbolConfiguration, cfg) : base_img;
            if (!img) img = base_img;

            PikiCGSize sz = ((fn_msg_size)p_objc_msgSend)(img, sel_size);
            if (sz.width > 0.5 && sz.height > 0.5) {
                double px_w = ceil(sz.width * scale);
                double px_h = ceil(sz.height * scale);
                PikiCGRect proposed = { 0.0, 0.0, px_w > 1.0 ? px_w : 1.0, px_h > 1.0 ? px_h : 1.0 };
                void *cg = ((fn_msg_cgimage)p_objc_msgSend)(img, sel_CGImageForProposedRect, &proposed, NULL, NULL);
                if (cg) {
                    size_t w = p_CGImageGetWidth(cg);
                    size_t h = p_CGImageGetHeight(cg);
                    if (w > 0 && h > 0 && w <= 4096 && h <= 4096) {
                        uint8_t *buf = (uint8_t *)calloc(w * h, 4);
                        if (buf) {
                            void *cs = p_CGColorSpaceCreateDeviceRGB();
                            if (cs) {
                                /* kCGImageAlphaPremultipliedLast == 1 */
                                void *ctx = p_CGBitmapContextCreate(buf, w, h, 8, w * 4, cs, 1u);
                                if (ctx) {
                                    PikiCGRect draw_rect = { 0.0, 0.0, (double)w, (double)h };
                                    p_CGContextDrawImage(ctx, draw_rect, cg);
                                    p_CGContextRelease(ctx);
                                    *out_w = (int)w;
                                    *out_h = (int)h;
                                    result = buf;
                                } else {
                                    free(buf);
                                }
                                p_CGColorSpaceRelease(cs);
                            } else {
                                free(buf);
                            }
                        }
                    }
                }
            }
        }
    }

    p_pool_pop(pool);
    return result;
}

int piki_measure_system_symbol(
    const char *symbol_name,
    double point_size,
    double *out_w,
    double *out_h
) {
    if (!symbol_name || symbol_name[0] == '\0' || !out_w || !out_h) return 0;
    pthread_once(&g_sf_once, piki_init_sf_bridge);
    if (!g_sf_ready) return 0;

    void *pool = p_pool_push();
    int ok = 0;

    void *ns_name = ((fn_msg_id_cstr)p_objc_msgSend)(cls_NSString, sel_stringWithUTF8String, symbol_name);
    if (ns_name) {
        void *base_img = ((fn_msg_id_id_id)p_objc_msgSend)(cls_NSImage, sel_imageWithSystemSymbolName, ns_name, NULL);
        if (base_img) {
            void *cfg = ((fn_msg_id_dd)p_objc_msgSend)(cls_NSImageSymbolConfiguration, sel_configurationWithPointSize, point_size, 0.0);
            void *img = cfg ? ((fn_msg_id_id)p_objc_msgSend)(base_img, sel_imageWithSymbolConfiguration, cfg) : base_img;
            if (!img) img = base_img;
            PikiCGSize sz = ((fn_msg_size)p_objc_msgSend)(img, sel_size);
            if (sz.width > 0.5 && sz.height > 0.5) {
                *out_w = sz.width;
                *out_h = sz.height;
                ok = 1;
            }
        }
    }

    p_pool_pop(pool);
    return ok;
}
#else
uint8_t *piki_render_system_symbol_rgba(
    const char *symbol_name,
    double point_size,
    double scale,
    int *out_w,
    int *out_h
) {
    (void)symbol_name;
    (void)point_size;
    (void)scale;
    (void)out_w;
    (void)out_h;
    return NULL;
}

int piki_measure_system_symbol(
    const char *symbol_name,
    double point_size,
    double *out_w,
    double *out_h
) {
    (void)symbol_name;
    (void)point_size;
    (void)out_w;
    (void)out_h;
    return 0;
}
#endif

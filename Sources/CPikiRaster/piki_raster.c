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

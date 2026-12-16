#ifndef PIKI_RASTER_H
#define PIKI_RASTER_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// PNG encoding to memory (caller frees with piki_free)
uint8_t *piki_encode_png_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    int stride_bytes,
    int *out_len
);

// JPEG encoding to memory (caller frees with piki_free)
uint8_t *piki_encode_jpeg_rgba(
    const uint8_t *rgba,
    int width,
    int height,
    int stride_bytes,
    int quality,
    int *out_len
);

// Image decoding to RGBA8888 (caller frees with piki_free)
uint8_t *piki_decode_image_rgba(
    const uint8_t *data,
    int data_len,
    int *out_width,
    int *out_height
);

void piki_free(void *ptr);

// TrueType font wrapper (opaque handle)
typedef struct PikiFontHandle PikiFontHandle;

PikiFontHandle *piki_font_create(const uint8_t *ttf_data, int ttf_len);
void piki_font_destroy(PikiFontHandle *font);

void piki_font_vmetrics(
    const PikiFontHandle *font,
    float pixel_height,
    float *out_ascent,
    float *out_descent,
    float *out_line_gap
);

float piki_font_measure_codepoint(
    const PikiFontHandle *font,
    float pixel_height,
    int codepoint,
    int next_codepoint
);

// Renders a single codepoint into an alpha bitmap (caller frees with piki_free)
uint8_t *piki_font_render_glyph(
    const PikiFontHandle *font,
    float pixel_height,
    int codepoint,
    int *out_w,
    int *out_h,
    int *out_xoff,
    int *out_yoff
);

// Renders a native macOS SF Symbol to RGBA8888 via dynamic AppKit/CoreGraphics bridge
// (returns NULL on non-Apple platforms or unknown symbol names; caller frees with piki_free).
uint8_t *piki_render_system_symbol_rgba(
    const char *symbol_name,
    double point_size,
    double scale,
    int *out_w,
    int *out_h
);

// Measures a native macOS SF Symbol's intrinsic point size for a given point_size
// (returns 1 on success, 0 on non-Apple platforms or unknown symbol names).
int piki_measure_system_symbol(
    const char *symbol_name,
    double point_size,
    double *out_w,
    double *out_h
);

#ifdef __cplusplus
}
#endif

#endif // PIKI_RASTER_H

/*
 * maofan-screen — Native ultra-lightweight framebuffer display daemon
 * for GL.iNet GL-VB7200BE (1.47" 172x320 RGB565 ST7789P3 + CST353X touch).
 *
 * Zero runtime dependencies beyond libc & libm (~80 KB static binary, <2 MB RSS).
 * Shares MaoFan's live data files (/tmp/maofan-*.json) and kernel sysfs.
 */

#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <time.h>
#include <unistd.h>

#ifdef __linux__
#include <linux/fb.h>
#include <linux/input.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#endif

#include "assets.h"
#include "qr_mini.h"

#define SCR_W 172
#define SCR_H 320
#define HIST_LEN 24
#define NUM_PAGES 4
#define MAX_CLIENTS 128
#define QR_AUTO_EXIT_SEC 60.0

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* Backlight paths on GL-VB7200BE */
#define BL_BRIGHTNESS_PATH "/sys/class/backlight/backlight/brightness"
#define BL_POWER_PATH      "/sys/class/backlight/backlight/bl_power"
#define BL_MAX_PATH        "/sys/class/backlight/backlight/max_brightness"

/* =========================================================================
 * Color & RGB565 Framebuffer Primitives
 * ========================================================================= */

typedef struct {
    uint8_t r, g, b;
} rgb_t;

static inline rgb_t RGB(uint8_t r, uint8_t g, uint8_t b) {
    rgb_t c = { r, g, b };
    return c;
}

static inline uint16_t pack565(uint8_t r, uint8_t g, uint8_t b) {
    return (uint16_t)(((r & 0xF8u) << 8) | ((g & 0xFCu) << 3) | (b >> 3));
}

static inline void unpack565(uint16_t p, uint8_t *r, uint8_t *g, uint8_t *b) {
    *r = (uint8_t)(((p >> 11) & 0x1Fu) * 255u / 31u);
    *g = (uint8_t)(((p >> 5) & 0x3Fu) * 255u / 63u);
    *b = (uint8_t)((p & 0x1Fu) * 255u / 31u);
}

static uint16_t g_fb[SCR_W * SCR_H];

static inline void fb_clear(rgb_t c) {
    uint16_t p = pack565(c.r, c.g, c.b);
    for (int i = 0; i < SCR_W * SCR_H; i++) g_fb[i] = p;
}

static inline void blend_px(int x, int y, rgb_t c, uint8_t a) {
    if ((unsigned)x >= SCR_W || (unsigned)y >= SCR_H || a == 0) return;
    int idx = y * SCR_W + x;
    if (a == 255) {
        g_fb[idx] = pack565(c.r, c.g, c.b);
        return;
    }
    uint8_t br, bg, bb;
    unpack565(g_fb[idx], &br, &bg, &bb);
    uint32_t inv = 255u - a;
    uint8_t r = (uint8_t)((c.r * (uint32_t)a + br * inv + 127u) / 255u);
    uint8_t g = (uint8_t)((c.g * (uint32_t)a + bg * inv + 127u) / 255u);
    uint8_t b = (uint8_t)((c.b * (uint32_t)a + bb * inv + 127u) / 255u);
    g_fb[idx] = pack565(r, g, b);
}

static inline float clampf(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static inline rgb_t lerp_rgb(rgb_t a, rgb_t b, float t) {
    t = clampf(t, 0.0f, 1.0f);
    return RGB(
        (uint8_t)(a.r + (b.r - a.r) * t + 0.5f),
        (uint8_t)(a.g + (b.g - a.g) * t + 0.5f),
        (uint8_t)(a.b + (b.b - a.b) * t + 0.5f)
    );
}

/* Signed distance to rounded rectangle centered at (cx, cy) with half-extents (hx, hy) */
static inline float sdf_rrect(float px, float py, float cx, float cy, float hx, float hy, float r) {
    float qx = fabsf(px - cx) - (hx - r);
    float qy = fabsf(py - cy) - (hy - r);
    float mx = qx > 0.0f ? qx : 0.0f;
    float my = qy > 0.0f ? qy : 0.0f;
    float outside = sqrtf(mx * mx + my * my);
    float inside = (qx > qy ? qx : qy);
    if (inside > 0.0f) inside = 0.0f;
    return outside + inside - r;
}

static void draw_rrect_grad(int x, int y, int w, int h, float r,
                            rgb_t top_c, rgb_t bot_c,
                            bool has_border, rgb_t border_c, uint8_t border_a) {
    float cx = x + w * 0.5f;
    float cy = y + h * 0.5f;
    float hx = w * 0.5f;
    float hy = h * 0.5f;
    int x0 = x - 1 < 0 ? 0 : x - 1;
    int y0 = y - 1 < 0 ? 0 : y - 1;
    int x1 = x + w + 1 > SCR_W ? SCR_W : x + w + 1;
    int y1 = y + h + 1 > SCR_H ? SCR_H : y + h + 1;

    for (int py = y0; py < y1; py++) {
        float ty = h > 1 ? (float)(py - y) / (float)(h - 1) : 0.0f;
        rgb_t fill_c = lerp_rgb(top_c, bot_c, ty);
        for (int px = x0; px < x1; px++) {
            float d = sdf_rrect(px + 0.5f, py + 0.5f, cx, cy, hx, hy, r);
            if (d < 0.7f) {
                float cov = clampf(0.5f - d, 0.0f, 1.0f);
                blend_px(px, py, fill_c, (uint8_t)(cov * 255.0f + 0.5f));
                if (has_border && d > -1.7f) {
                    /* 1px anti-aliased inner border */
                    float b_in = clampf(d + 1.5f, 0.0f, 1.0f);
                    float b_out = clampf(0.5f - d, 0.0f, 1.0f);
                    float ba = b_in * b_out * (border_a / 255.0f);
                    if (ba > 0.01f) {
                        blend_px(px, py, border_c, (uint8_t)(ba * 255.0f + 0.5f));
                    }
                }
            }
        }
    }
}

static void draw_rrect(int x, int y, int w, int h, float r,
                       rgb_t fill_c, bool has_border, rgb_t border_c) {
    draw_rrect_grad(x, y, w, h, r, fill_c, fill_c, has_border, border_c, 255);
}

static void draw_circle(float cx, float cy, float r, rgb_t c, uint8_t a) {
    int x0 = (int)floorf(cx - r - 1.0f);
    int y0 = (int)floorf(cy - r - 1.0f);
    int x1 = (int)ceilf(cx + r + 1.0f);
    int y1 = (int)ceilf(cy + r + 1.0f);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > SCR_W) x1 = SCR_W;
    if (y1 > SCR_H) y1 = SCR_H;
    for (int py = y0; py < y1; py++) {
        for (int px = x0; px < x1; px++) {
            float dx = (px + 0.5f) - cx;
            float dy = (py + 0.5f) - cy;
            float d = sqrtf(dx * dx + dy * dy) - r;
            if (d < 0.7f) {
                float cov = clampf(0.5f - d, 0.0f, 1.0f);
                blend_px(px, py, c, (uint8_t)(cov * a + 0.5f));
            }
        }
    }
}

static void draw_hline(int x0, int x1, int y, rgb_t c, uint8_t a) {
    if ((unsigned)y >= SCR_H) return;
    if (x0 < 0) x0 = 0;
    if (x1 > SCR_W) x1 = SCR_W;
    for (int x = x0; x < x1; x++) blend_px(x, y, c, a);
}

static void draw_vline(int x, int y0, int y1, rgb_t c, uint8_t a) {
    if ((unsigned)x >= SCR_W) return;
    if (y0 < 0) y0 = 0;
    if (y1 > SCR_H) y1 = SCR_H;
    for (int y = y0; y < y1; y++) blend_px(x, y, c, a);
}

static void draw_aa_segment(float x0, float y0, float x1, float y1, float half_w, rgb_t c) {
    int bx0 = (int)floorf((x0 < x1 ? x0 : x1) - half_w - 2.0f);
    int by0 = (int)floorf((y0 < y1 ? y0 : y1) - half_w - 2.0f);
    int bx1 = (int)ceilf((x0 > x1 ? x0 : x1) + half_w + 2.0f);
    int by1 = (int)ceilf((y0 > y1 ? y0 : y1) + half_w + 2.0f);
    if (bx0 < 0) bx0 = 0;
    if (by0 < 0) by0 = 0;
    if (bx1 > SCR_W) bx1 = SCR_W;
    if (by1 > SCR_H) by1 = SCR_H;
    float vx = x1 - x0, vy = y1 - y0;
    float vlen2 = vx * vx + vy * vy;
    for (int py = by0; py < by1; py++) {
        for (int px = bx0; px < bx1; px++) {
            float fx = px + 0.5f, fy = py + 0.5f;
            float t = vlen2 > 1e-6f ? clampf(((fx - x0) * vx + (fy - y0) * vy) / vlen2, 0.0f, 1.0f) : 0.0f;
            float dx = fx - (x0 + vx * t);
            float dy = fy - (y0 + vy * t);
            float d = sqrtf(dx * dx + dy * dy) - half_w;
            if (d < 0.7f) {
                float cov = clampf(0.5f - d, 0.0f, 1.0f);
                blend_px(px, py, c, (uint8_t)(cov * 255.0f + 0.5f));
            }
        }
    }
}

/* Frameless smooth dual-curve waveform (V5 Page 0: orange RX + sky-blue TX) */
static void draw_dual_waveform(int x_left, int y_top, int w, int h,
                               const float *rx_s, const float *tx_s, int n,
                               rgb_t rx_c, rgb_t tx_c) {
    if (n < 2 || w < 8 || h < 8) return;
    float max_v = 12800.0f; /* 100 Kbps floor so idle stays calm */
    for (int i = 0; i < n; i++) {
        if (rx_s[i] > max_v) max_v = rx_s[i];
        if (tx_s[i] > max_v) max_v = tx_s[i];
    }
    max_v *= 1.15f;

    int x_right = x_left + w - 1;
    int y_bot = y_top + h - 1;
    float rx_x[HIST_LEN], rx_y[HIST_LEN], tx_y[HIST_LEN];
    for (int i = 0; i < n; i++) {
        rx_x[i] = x_left + (float)(x_right - x_left) * (float)i / (float)(n - 1);
        float fr = clampf(rx_s[i] / max_v, 0.0f, 1.0f);
        float ft = clampf(tx_s[i] / max_v, 0.0f, 1.0f);
        rx_y[i] = (float)(y_bot - 4) - fr * (float)(h - 7);
        tx_y[i] = (float)(y_bot - 2) - ft * (float)(h - 7);
    }

    /* Subtle area fills (download first, upload second) */
    for (int layer = 0; layer < 2; layer++) {
        const float *ys = layer == 0 ? rx_y : tx_y;
        rgb_t col = layer == 0 ? rx_c : tx_c;
        float top_alpha = layer == 0 ? 0.22f : 0.16f;
        for (int px = x_left; px <= x_right; px++) {
            float u = (float)(px - x_left) / (float)(x_right - x_left) * (float)(n - 1);
            int idx = (int)u;
            if (idx >= n - 1) idx = n - 2;
            float frac = u - (float)idx;
            float sy = ys[idx] + (ys[idx + 1] - ys[idx]) * frac;
            int y_start = (int)floorf(sy);
            if (y_start < y_top) y_start = y_top;
            for (int py = y_start; py <= y_bot; py++) {
                float depth = clampf((float)(py - sy) / (float)(y_bot - sy + 1.0f), 0.0f, 1.0f);
                float alpha = top_alpha * (1.0f - depth * 0.92f);
                if (py == y_start) alpha *= clampf((py + 1.0f) - sy, 0.0f, 1.0f);
                if (alpha > 0.008f) blend_px(px, py, col, (uint8_t)(alpha * 255.0f + 0.5f));
            }
        }
    }

    /* Crisp anti-aliased curves on top */
    for (int i = 0; i < n - 1; i++) {
        draw_aa_segment(rx_x[i], rx_y[i], rx_x[i + 1], rx_y[i + 1], 1.0f, rx_c);
        draw_aa_segment(rx_x[i], tx_y[i], rx_x[i + 1], tx_y[i + 1], 0.9f, tx_c);
    }
}

/* Open-bottom circular arc gauge (240 deg sweep, start=150 deg -> end=390 deg clockwise)
 * with bright white tip dot pointer */
static void draw_arc_gauge(float cx, float cy, float radius, float stroke_w,
                           float frac, rgb_t track_c, rgb_t start_c, rgb_t end_c) {
    frac = clampf(frac, 0.0f, 1.0f);
    float half_w = stroke_w * 0.5f;
    float start_deg = 150.0f;
    float total_deg = 240.0f;
    float fill_deg = total_deg * frac;

    float r_outer = radius + half_w + 1.5f;
    int x0 = (int)floorf(cx - r_outer);
    int y0 = (int)floorf(cy - r_outer);
    int x1 = (int)ceilf(cx + r_outer);
    int y1 = (int)ceilf(cy + r_outer);
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > SCR_W) x1 = SCR_W;
    if (y1 > SCR_H) y1 = SCR_H;

    /* Precompute cap endpoints for smooth rounded ends */
    float s_rad = start_deg * (float)(M_PI / 180.0);
    float e_rad = (start_deg + total_deg) * (float)(M_PI / 180.0);
    float f_rad = (start_deg + fill_deg) * (float)(M_PI / 180.0);
    float sx = cx + cosf(s_rad) * radius, sy = cy + sinf(s_rad) * radius;
    float ex = cx + cosf(e_rad) * radius, ey = cy + sinf(e_rad) * radius;
    float fx = cx + cosf(f_rad) * radius, fy = cy + sinf(f_rad) * radius;

    for (int py = y0; py < y1; py++) {
        for (int px = x0; px < x1; px++) {
            float dx = (px + 0.5f) - cx;
            float dy = (py + 0.5f) - cy;
            float dist = sqrtf(dx * dx + dy * dy);
            float ang = atan2f(dy, dx) * (float)(180.0 / M_PI);
            if (ang < 0.0f) ang += 360.0f;
            float rel = ang - start_deg;
            if (rel < 0.0f) rel += 360.0f;

            /* Distance to track arc (with rounded caps) */
            float d_track;
            if (rel <= total_deg) {
                d_track = fabsf(dist - radius) - half_w;
            } else {
                float ds = sqrtf((px + 0.5f - sx) * (px + 0.5f - sx) + (py + 0.5f - sy) * (py + 0.5f - sy)) - half_w;
                float de = sqrtf((px + 0.5f - ex) * (px + 0.5f - ex) + (py + 0.5f - ey) * (py + 0.5f - ey)) - half_w;
                d_track = ds < de ? ds : de;
            }
            if (d_track < 0.7f) {
                float cov = clampf(0.5f - d_track, 0.0f, 1.0f);
                blend_px(px, py, track_c, (uint8_t)(cov * 255.0f + 0.5f));
            }

            /* Distance to filled arc (with rounded caps) */
            if (frac > 0.005f) {
                float d_fill;
                float prog = 0.0f;
                if (rel <= fill_deg) {
                    d_fill = fabsf(dist - radius) - half_w;
                    prog = fill_deg > 1.0f ? rel / fill_deg : 0.0f;
                } else {
                    float ds = sqrtf((px + 0.5f - sx) * (px + 0.5f - sx) + (py + 0.5f - sy) * (py + 0.5f - sy)) - half_w;
                    float df = sqrtf((px + 0.5f - fx) * (px + 0.5f - fx) + (py + 0.5f - fy) * (py + 0.5f - fy)) - half_w;
                    if (ds < df) { d_fill = ds; prog = 0.0f; }
                    else { d_fill = df; prog = 1.0f; }
                }
                if (d_fill < 0.7f) {
                    float cov = clampf(0.5f - d_fill, 0.0f, 1.0f);
                    rgb_t col = lerp_rgb(start_c, end_c, prog);
                    blend_px(px, py, col, (uint8_t)(cov * 255.0f + 0.5f));
                }
            }
        }
    }

    /* Crisp bright white pointer dot at the tip of the progress arc */
    if (frac > 0.005f) {
        draw_circle(fx, fy, 2.3f, RGB(255, 255, 255), 255);
    }
}

/* =========================================================================
 * 4-bit Anti-Aliased Icon & UTF-8 Text Renderer
 * ========================================================================= */

static void draw_icon(const mf_icon_t *ic, int x, int y, rgb_t c, uint8_t opacity) {
    int total = ic->w * ic->h;
    for (int i = 0; i < total; i++) {
        uint8_t byte = ic->data[i >> 1];
        uint8_t n4 = (i & 1) ? (byte & 0x0Fu) : (byte >> 4);
        if (n4 == 0) continue;
        uint8_t a = (uint8_t)((n4 * 17u * opacity + 127u) / 255u);
        blend_px(x + (i % ic->w), y + (i / ic->w), c, a);
    }
}

static uint32_t utf8_next(const char **p) {
    const unsigned char *s = (const unsigned char *)(*p);
    if (!*s) return 0;
    uint32_t cp;
    if (s[0] < 0x80) {
        cp = s[0]; *p += 1;
    } else if ((s[0] & 0xE0) == 0xC0 && s[1]) {
        cp = ((s[0] & 0x1Fu) << 6) | (s[1] & 0x3Fu); *p += 2;
    } else if ((s[0] & 0xF0) == 0xE0 && s[1] && s[2]) {
        cp = ((s[0] & 0x0Fu) << 12) | ((s[1] & 0x3Fu) << 6) | (s[2] & 0x3Fu); *p += 3;
    } else if ((s[0] & 0xF8) == 0xF0 && s[1] && s[2] && s[3]) {
        cp = ((s[0] & 0x07u) << 18) | ((s[1] & 0x3Fu) << 12) | ((s[2] & 0x3Fu) << 6) | (s[3] & 0x3Fu); *p += 4;
    } else {
        cp = '?'; *p += 1;
    }
    return cp;
}

static const mf_glyph_t *find_glyph(const mf_font_t *f, uint32_t cp) {
    int lo = 0, hi = (int)f->count - 1;
    while (lo <= hi) {
        int mid = (lo + hi) >> 1;
        uint32_t mcp = f->glyphs[mid].cp;
        if (mcp == cp) return &f->glyphs[mid];
        if (mcp < cp) lo = mid + 1;
        else hi = mid - 1;
    }
    return NULL;
}

static int measure_text(const mf_font_t *f, const char *s) {
    int w = 0;
    while (*s) {
        uint32_t cp = utf8_next(&s);
        const mf_glyph_t *g = find_glyph(f, cp);
        if (g) w += g->adv;
        else w += f->size / 2;
    }
    return w;
}

static void draw_text(const mf_font_t *f, int x, int baseline_y, const char *s, rgb_t c) {
    int cx = x;
    while (*s) {
        uint32_t cp = utf8_next(&s);
        const mf_glyph_t *g = find_glyph(f, cp);
        if (!g) {
            cx += f->size / 2;
            continue;
        }
        if (g->w > 0 && g->h > 0) {
            int gx = cx + g->ox;
            int gy = baseline_y + g->oy;
            const uint8_t *d = f->data + g->off;
            int total = g->w * g->h;
            for (int i = 0; i < total; i++) {
                uint8_t byte = d[i >> 1];
                uint8_t n4 = (i & 1) ? (byte & 0x0Fu) : (byte >> 4);
                if (n4 == 0) continue;
                blend_px(gx + (i % g->w), gy + (i / g->w), c, (uint8_t)(n4 * 17u));
            }
        }
        cx += g->adv;
    }
}

static void draw_text_right(const mf_font_t *f, int right_x, int baseline_y, const char *s, rgb_t c) {
    int w = measure_text(f, s);
    draw_text(f, right_x - w, baseline_y, s, c);
}

static void draw_text_center(const mf_font_t *f, int center_x, int baseline_y, const char *s, rgb_t c) {
    int w = measure_text(f, s);
    draw_text(f, center_x - w / 2, baseline_y, s, c);
}

static bool text_all_glyphs_present(const mf_font_t *f, const char *s) {
    if (!s || !*s) return false;
    bool has_nonspace = false;
    while (*s) {
        uint32_t cp = utf8_next(&s);
        if (cp > 0x20) has_nonspace = true;
        if (!find_glyph(f, cp)) return false;
    }
    return has_nonspace;
}

static void draw_text_ellipsis(const mf_font_t *f, int x, int baseline_y, int max_w, const char *s, rgb_t c) {
    if (!s || !*s) return;
    if (measure_text(f, s) <= max_w) {
        draw_text(f, x, baseline_y, s, c);
        return;
    }
    int dots_w = measure_text(f, "...");
    int limit = max_w - dots_w;
    if (limit < 0) limit = 0;
    char out[96];
    size_t pos = 0;
    int w = 0;
    const char *p = s;
    while (*p) {
        const char *prev = p;
        uint32_t cp = utf8_next(&p);
        const mf_glyph_t *g = find_glyph(f, cp);
        int adv = g ? g->adv : f->size / 2;
        if (w + adv > limit) break;
        size_t clen = (size_t)(p - prev);
        if (pos + clen + 4 >= sizeof(out)) break;
        memcpy(out + pos, prev, clen);
        pos += clen;
        w += adv;
    }
    memcpy(out + pos, "...", 4);
    draw_text(f, x, baseline_y, out, c);
}

static void draw_text_center_ellipsis(const mf_font_t *f, int center_x, int baseline_y, int max_w, const char *s, rgb_t c) {
    if (!s || !*s) return;
    int w = measure_text(f, s);
    if (w <= max_w) {
        draw_text(f, center_x - w / 2, baseline_y, s, c);
        return;
    }
    draw_text_ellipsis(f, center_x - max_w / 2, baseline_y, max_w, s, c);
}

/* =========================================================================
 * System & MaoFan Data Collector
 * ========================================================================= */

typedef enum {
    SUB_NONE = 0,
    SUB_CLIENT_LIST = 1,
    SUB_CLIENT_DETAIL = 2,
    SUB_WIFI_QR = 3
} mf_subpage_t;

#define DETAIL_HIST_LEN 30

typedef struct {
    char mac[20];
    char ip[20];
    char name[40];
    char access[12]; /* "5G", "2.4G", "6G", "有线", "" */
    float rx_bps;
    float tx_bps;
    uint64_t today_rx;
    uint64_t today_tx;
    uint64_t today_bytes;
} mf_client_t;

typedef struct {
    bool valid;
    char band[8];
    char ssid[68];
    char pass[68];
    bool open_net;
    qr_code_t qr;
    bool qr_ok;
} mf_wifi_qr_t;

typedef struct {
    /* Traffic */
    bool wan_up;
    char wan_devs[4][24];
    int wan_dev_count;
    uint64_t prev_rx_bytes, prev_tx_bytes;
    double prev_ts;
    bool has_prev_bytes;
    bool use_wan_sample;

    float rx_bps; /* download bytes/sec */
    float tx_bps; /* upload bytes/sec */
    float rx_hist[HIST_LEN];
    float tx_hist[HIST_LEN];
    bool hist_seeded;

    uint64_t today_bytes;

    /* Network / NAT */
    char nat_type[32];     /* full-cone, restricted, port-restricted, symmetric, open, unknown */
    char wan_mode[24];     /* DHCP 动态 / PPPoE 拨号 / 静态 IP / 无线中继 / 蜂窝网络 / USB 共享 / 未连接 */
    int ipv4_state;        /* 0=none, 1=private/intranet, 2=public */
    bool has_ipv6;         /* true if any non-lo global unicast 2000::/3 IPv6 exists */
    int active_conns;      /* /proc/sys/net/netfilter/nf_conntrack_count */
    float gw_latency_ms;   /* <0 if unavailable */
    int hw_offload;        /* 0=off, 1=sw, 2=hw */
    int fullcone;          /* 0=off, 1=on */
    char tcp_cc[24];       /* cubic, bbr, reno */
    uint64_t uptime_sec;   /* system uptime from /proc/uptime */

    /* Hardware */
    int cpu_cores;
    int cpu_pct;
    int mem_pct;
    int flash_pct;
    int cpu_temp;          /* -1 if unavailable */
    int wifi_temp;         /* -1 if unavailable */
    int online_clients;

    /* Online LAN Clients (for Page 0 drilldown) */
    mf_client_t clients[MAX_CLIENTS];
    int client_count;

    /* 1-second direct kernel live sampler for active SUB_CLIENT_DETAIL */
    char detail_mac[20];
    int detail_mode;             /* 0=history.json fallback, 1=wifi(iw station get), 2=wired(sysfs) */
    int detail_if_cnt;
    char detail_ifaces[2][24];
    char detail_sta_macs[2][20];
    uint64_t detail_prev_rx;     /* client download bytes (router TX) */
    uint64_t detail_prev_tx;     /* client upload bytes (router RX) */
    double detail_prev_ts;
    double detail_last_resolve;
    bool detail_has_prev;
    bool detail_live_valid;
    float detail_rx_bps;
    float detail_tx_bps;
    float detail_rx_hist[DETAIL_HIST_LEN];
    float detail_tx_hist[DETAIL_HIST_LEN];

    /* Main Wi-Fi QR Codes ([0]=5G, [1]=2.4G) */
    bool disable_wifi_qr;
    mf_wifi_qr_t wifi_qr[2];

    /* CPU /proc/stat delta */
    uint64_t prev_cpu_total, prev_cpu_idle;
    bool has_prev_cpu;

    /* Timestamps for slower polls */
    time_t last_slow_poll;
} mf_state_t;

static double mono_now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
}

static char *read_file_buf(const char *path, size_t max_bytes, size_t *out_len) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return NULL;
    char *buf = malloc(max_bytes + 1);
    if (!buf) { close(fd); return NULL; }
    size_t total = 0;
    while (total < max_bytes) {
        ssize_t n = read(fd, buf + total, max_bytes - total);
        if (n <= 0) break;
        total += (size_t)n;
    }
    close(fd);
    buf[total] = '\0';
    if (out_len) *out_len = total;
    return buf;
}

static bool read_u64_file(const char *path, uint64_t *out) {
    char buf[64];
    int fd = open(path, O_RDONLY);
    if (fd < 0) return false;
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n <= 0) return false;
    buf[n] = '\0';
    *out = strtoull(buf, NULL, 10);
    return true;
}

static bool write_str_file(const char *path, const char *val) {
    int fd = open(path, O_WRONLY);
    if (fd < 0) return false;
    ssize_t len = (ssize_t)strlen(val);
    ssize_t n = write(fd, val, (size_t)len);
    close(fd);
    return n == len;
}

/* Lightweight JSON helpers for flat/known MaoFan fields */
static bool json_get_double(const char *json, const char *key, double *out) {
    char pat[64];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return false;
    p += strlen(pat);
    while (*p && (*p == ' ' || *p == '\t' || *p == ':')) p++;
    if (!*p || (*p != '-' && !isdigit((unsigned char)*p))) return false;
    *out = strtod(p, NULL);
    return true;
}

static bool json_get_str(const char *json, const char *key, char *out, size_t out_sz) {
    char pat[64];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return false;
    p += strlen(pat);
    while (*p && (*p == ' ' || *p == '\t' || *p == ':')) p++;
    if (*p != '"') return false;
    p++;
    size_t i = 0;
    while (*p && *p != '"' && i + 1 < out_sz) {
        if (*p == '\\' && p[1]) p++;
        out[i++] = *p++;
    }
    out[i] = '\0';
    return true;
}

static void push_hist(float *arr, float v) {
    memmove(arr, arr + 1, sizeof(float) * (HIST_LEN - 1));
    arr[HIST_LEN - 1] = v;
}

/* Parse /tmp/maofan-history.json */
static void poll_history_json(mf_state_t *st) {
    st->use_wan_sample = false;
    size_t len = 0;
    char *buf = read_file_buf("/tmp/maofan-history.json", 131072, &len);
    if (!buf) return;

    double val = 0;
    if (json_get_double(buf, "gateway_latency_ms", &val)) {
        st->gw_latency_ms = (float)val;
    } else {
        st->gw_latency_ms = -1.0f;
    }

    /* Parse up_devices: [ "eth1", ... ] */
    const char *up = strstr(buf, "\"up_devices\"");
    if (up) {
        const char *lb = strchr(up, '[');
        const char *rb = lb ? strchr(lb, ']') : NULL;
        if (lb && rb) {
            st->wan_dev_count = 0;
            const char *p = lb + 1;
            while (p < rb && st->wan_dev_count < 4) {
                const char *q1 = strchr(p, '"');
                if (!q1 || q1 >= rb) break;
                const char *q2 = strchr(q1 + 1, '"');
                if (!q2 || q2 >= rb) break;
                size_t dlen = (size_t)(q2 - q1 - 1);
                if (dlen > 0 && dlen < sizeof(st->wan_devs[0])) {
                    memcpy(st->wan_devs[st->wan_dev_count], q1 + 1, dlen);
                    st->wan_devs[st->wan_dev_count][dlen] = '\0';
                    st->wan_dev_count++;
                }
                p = q2 + 1;
            }
            st->wan_up = (st->wan_dev_count > 0);
        }
    }

    /* Seed initial waveform from wan_samples on first read */
    if (!st->hist_seeded) {
        const char *ws = strstr(buf, "\"wan_samples\"");
        if (ws) {
            const char *p = strchr(ws, '[');
            if (p) {
                p++;
                float tmp_rx[128], tmp_tx[128];
                int cnt = 0;
                while (*p && *p != ']') {
                    while (*p && *p != '[' && *p != ']') p++;
                    if (*p != '[') break;
                    p++;
                    double ts = 0, rx = 0, tx = 0;
                    char *end = NULL;
                    ts = strtod(p, &end); (void)ts;
                    if (end && *end) {
                        while (*end && (*end == ',' || *end == ' ')) end++;
                        rx = strtod(end, &end);
                        while (*end && (*end == ',' || *end == ' ')) end++;
                        tx = strtod(end, &end);
                        if (cnt < 128) {
                            tmp_rx[cnt] = (float)(rx > 0 ? rx : 0);
                            tmp_tx[cnt] = (float)(tx > 0 ? tx : 0);
                            cnt++;
                        }
                    }
                    while (*p && *p != ']') p++;
                    if (*p == ']') p++;
                }
                if (cnt > 0) {
                    int start = cnt > HIST_LEN ? cnt - HIST_LEN : 0;
                    int fill = cnt - start;
                    int offset = HIST_LEN - fill;
                    memset(st->rx_hist, 0, sizeof(st->rx_hist));
                    memset(st->tx_hist, 0, sizeof(st->tx_hist));
                    for (int i = 0; i < fill; i++) {
                        st->rx_hist[offset + i] = tmp_rx[start + i];
                        st->tx_hist[offset + i] = tmp_tx[start + i];
                    }
                    st->rx_bps = st->rx_hist[HIST_LEN - 1];
                    st->tx_bps = st->tx_hist[HIST_LEN - 1];
                    st->hist_seeded = true;
                }
            }
        }
    }

    /* PPPoE counters may miss offloaded traffic. Use the same fresh, reconciled
     * sample as LuCI for those links, keeping sysfs baselines warm for fallback. */
    bool pppoe = false;
    for (int i = 0; i < st->wan_dev_count; ++i)
        if (strncmp(st->wan_devs[i], "pppoe-", 6) == 0) pppoe = true;
    const char *wl = strstr(buf, "\"wan_latest\"");
    double updated, interval, stamp, rx, tx;
    double now = (double)time(NULL);
    if (wl && json_get_double(buf, "updated", &updated) &&
        json_get_double(buf, "interval", &interval) && interval >= 1 && interval <= 30 &&
        json_get_double(wl, "time", &stamp) && stamp == updated &&
        now >= stamp && now - stamp <= 2 * interval &&
        json_get_double(wl, "rx", &rx) && rx >= 0 &&
        json_get_double(wl, "tx", &tx) && tx >= 0) {
        st->use_wan_sample = pppoe;
        if (pppoe || !st->has_prev_bytes) {
            st->rx_bps = (float)rx;
            st->tx_bps = (float)tx;
        }
    }

    free(buf);
}

/* Real 1-second WAN rate directly from /sys/class/net/<dev>/statistics */
static void poll_wan_rates_1s(mf_state_t *st) {
    if (st->wan_dev_count <= 0) {
        st->rx_bps = 0.0f;
        st->tx_bps = 0.0f;
        push_hist(st->rx_hist, 0.0f);
        push_hist(st->tx_hist, 0.0f);
        st->has_prev_bytes = false;
        return;
    }

    uint64_t sum_rx = 0, sum_tx = 0;
    bool ok = false;
    for (int i = 0; i < st->wan_dev_count; i++) {
        char p_rx[128], p_tx[128];
        uint64_t r = 0, t = 0;
        snprintf(p_rx, sizeof(p_rx), "/sys/class/net/%s/statistics/rx_bytes", st->wan_devs[i]);
        snprintf(p_tx, sizeof(p_tx), "/sys/class/net/%s/statistics/tx_bytes", st->wan_devs[i]);
        if (read_u64_file(p_rx, &r) && read_u64_file(p_tx, &t)) {
            sum_rx += r;
            sum_tx += t;
            ok = true;
        }
    }
    if (!ok) return;

    double now = mono_now();
    if (st->has_prev_bytes && now > st->prev_ts + 0.2) {
        double dt = now - st->prev_ts;
        double drx = (sum_rx >= st->prev_rx_bytes) ? (double)(sum_rx - st->prev_rx_bytes) : 0.0;
        double dtx = (sum_tx >= st->prev_tx_bytes) ? (double)(sum_tx - st->prev_tx_bytes) : 0.0;
        if (!st->use_wan_sample) {
            st->rx_bps = (float)(drx / dt);
            st->tx_bps = (float)(dtx / dt);
        }
        push_hist(st->rx_hist, st->rx_bps);
        push_hist(st->tx_hist, st->tx_bps);
    }
    st->prev_rx_bytes = sum_rx;
    st->prev_tx_bytes = sum_tx;
    st->prev_ts = now;
    st->has_prev_bytes = true;
}

/* Parse /tmp/maofan-daily.json for today's total traffic */
static void poll_daily_json(mf_state_t *st) {
    char *buf = read_file_buf("/tmp/maofan-daily.json", 262144, NULL);
    if (!buf) return;

    char today[16] = "";
    if (!json_get_str(buf, "today", today, sizeof(today)) || !today[0]) {
        free(buf);
        return;
    }

    uint64_t total = 0;
    char day_key[24];
    snprintf(day_key, sizeof(day_key), "\"%s\"", today);

    /* Prefer wan_days[today]: [rx, tx] */
    const char *wd = strstr(buf, "\"wan_days\"");
    if (wd) {
        const char *dk = strstr(wd, day_key);
        if (dk) {
            const char *lb = strchr(dk, '[');
            if (lb) {
                char *end = NULL;
                double rx = strtod(lb + 1, &end);
                if (end) {
                    while (*end && (*end == ',' || *end == ' ')) end++;
                    double tx = strtod(end, NULL);
                    if (rx >= 0 && tx >= 0) total = (uint64_t)(rx + tx);
                }
            }
        }
    }

    /* Fallback: sum days[today] per-MAC entries */
    if (total == 0) {
        const char *ds = strstr(buf, "\"days\"");
        const char *dk = ds ? strstr(ds, day_key) : NULL;
        const char *ob = dk ? strchr(dk, '{') : NULL;
        if (ob) {
            const char *p = ob + 1;
            int depth = 1;
            while (*p && depth > 0) {
                if (*p == '{') depth++;
                else if (*p == '}') { depth--; break; }
                else if (*p == '[') {
                    char *end = NULL;
                    double rx = strtod(p + 1, &end);
                    if (end) {
                        while (*end && (*end == ',' || *end == ' ')) end++;
                        double tx = strtod(end, &end);
                        if (rx > 0) total += (uint64_t)rx;
                        if (tx > 0) total += (uint64_t)tx;
                        p = end;
                        continue;
                    }
                }
                p++;
            }
        }
    }

    st->today_bytes = total;
    free(buf);
}

static bool is_public_ipv4(const char *ip) {
    unsigned int a = 0, b = 0, c = 0, d = 0;
    if (!ip || sscanf(ip, "%u.%u.%u.%u", &a, &b, &c, &d) != 4) return false;
    if (a > 255 || b > 255 || c > 255 || d > 255) return false;
    if (a == 0 || a == 10 || a == 127 || a >= 224) return false;
    if (a == 100 && b >= 64 && b <= 127) return false; /* CGNAT */
    if (a == 169 && b == 254) return false;
    if (a == 172 && b >= 16 && b <= 31) return false;
    if (a == 192 && b == 168) return false;
    if (a == 192 && b == 0 && c == 2) return false;
    if (a == 198 && (b == 18 || b == 19)) return false;
    return true;
}

static void uci_match_net_sec(bool in_iface, const char *cur_sec, const char *cur_proto,
                              const char *cur_dev, const char *dev,
                              char *wan_proto, size_t wp_sz,
                              char *matched_proto, size_t mp_sz,
                              char *matched_sec, size_t ms_sz) {
    if (!in_iface || !cur_sec[0]) return;
    if (strcmp(cur_sec, "wan") == 0 && cur_proto[0]) {
        snprintf(wan_proto, wp_sz, "%s", cur_proto);
    }
    if (dev[0] && cur_dev[0] && strcmp(cur_dev, dev) == 0 && cur_proto[0]) {
        snprintf(matched_proto, mp_sz, "%s", cur_proto);
        snprintf(matched_sec, ms_sz, "%s", cur_sec);
    }
}

static void detect_wan_mode(mf_state_t *st) {
    if (!st->wan_up) {
        strcpy(st->wan_mode, "未连接");
        return;
    }

    char dev[32] = "";
    if (st->wan_dev_count > 0 && st->wan_devs[0][0]) {
        snprintf(dev, sizeof(dev), "%s", st->wan_devs[0]);
    } else {
        /* Fallback: default route interface from /proc/net/route */
        FILE *rfp = fopen("/proc/net/route", "r");
        if (rfp) {
            char line[256];
            if (fgets(line, sizeof(line), rfp)) {
                while (fgets(line, sizeof(line), rfp)) {
                    char iface[32], dest[16];
                    if (sscanf(line, "%31s %15s", iface, dest) == 2 && strcmp(dest, "00000000") == 0) {
                        snprintf(dev, sizeof(dev), "%s", iface);
                        break;
                    }
                }
            }
            fclose(rfp);
        }
    }

    /* Fast device-level classification */
    if (strncmp(dev, "pppoe-", 6) == 0) {
        strcpy(st->wan_mode, "PPPoE 拨号");
        return;
    }
    if (dev[0]) {
        char wpath1[96], wpath2[96];
        snprintf(wpath1, sizeof(wpath1), "/sys/class/net/%s/wireless", dev);
        snprintf(wpath2, sizeof(wpath2), "/sys/class/net/%s/phy80211", dev);
        if (access(wpath1, F_OK) == 0 || access(wpath2, F_OK) == 0 ||
            strncmp(dev, "apcli", 5) == 0 || strncmp(dev, "sta", 3) == 0) {
            strcpy(st->wan_mode, "无线中继");
            return;
        }
        if (strncmp(dev, "wwan", 4) == 0 || strncmp(dev, "rmnet", 5) == 0 ||
            strncmp(dev, "qmi", 3) == 0 || strncmp(dev, "ccmni", 5) == 0 ||
            strncmp(dev, "usb4g", 5) == 0) {
            strcpy(st->wan_mode, "蜂窝网络");
            return;
        }
        if (strncmp(dev, "usb", 3) == 0 || strncmp(dev, "rndis", 5) == 0 ||
            strncmp(dev, "eth_tether", 10) == 0) {
            strcpy(st->wan_mode, "USB 共享");
            return;
        }
    }

    /* Inspect /etc/config/network for proto matching dev (or fallback to 'wan') */
    char matched_proto[24] = "";
    char matched_sec[24] = "";
    char wan_proto[24] = "";
    FILE *fp = fopen("/etc/config/network", "r");
    if (fp) {
        char line[256];
        char cur_sec[24] = "";
        char cur_proto[24] = "";
        char cur_dev[32] = "";
        bool in_iface = false;

        while (fgets(line, sizeof(line), fp)) {
            char *s = line;
            while (*s == ' ' || *s == '\t') s++;
            if (strncmp(s, "config ", 7) == 0) {
                uci_match_net_sec(in_iface, cur_sec, cur_proto, cur_dev, dev,
                                  wan_proto, sizeof(wan_proto),
                                  matched_proto, sizeof(matched_proto),
                                  matched_sec, sizeof(matched_sec));
                in_iface = false;
                cur_sec[0] = cur_proto[0] = cur_dev[0] = '\0';
                char typ[24] = "", name[24] = "";
                if (sscanf(s + 7, "%23s %23s", typ, name) >= 2 && strcmp(typ, "interface") == 0) {
                    in_iface = true;
                    char *q = name;
                    if (*q == '\'' || *q == '"') q++;
                    size_t l = strlen(q);
                    while (l > 0 && (q[l - 1] == '\'' || q[l - 1] == '"')) q[--l] = '\0';
                    snprintf(cur_sec, sizeof(cur_sec), "%s", q);
                }
            } else if (in_iface && strncmp(s, "option ", 7) == 0) {
                char key[24] = "", val[32] = "";
                if (sscanf(s + 7, "%23s %31s", key, val) == 2) {
                    char *v = val;
                    if (*v == '\'' || *v == '"') v++;
                    size_t l = strlen(v);
                    while (l > 0 && (v[l - 1] == '\'' || v[l - 1] == '"')) v[--l] = '\0';
                    if (strcmp(key, "proto") == 0) snprintf(cur_proto, sizeof(cur_proto), "%s", v);
                    else if (strcmp(key, "device") == 0 || strcmp(key, "ifname") == 0) snprintf(cur_dev, sizeof(cur_dev), "%s", v);
                }
            }
        }
        uci_match_net_sec(in_iface, cur_sec, cur_proto, cur_dev, dev,
                          wan_proto, sizeof(wan_proto),
                          matched_proto, sizeof(matched_proto),
                          matched_sec, sizeof(matched_sec));
        fclose(fp);
    }

    const char *p = matched_proto[0] ? matched_proto : wan_proto;
    if (strcmp(p, "pppoe") == 0) strcpy(st->wan_mode, "PPPoE 拨号");
    else if (strcmp(p, "static") == 0) strcpy(st->wan_mode, "静态 IP");
    else if (strcmp(p, "qmi") == 0 || strcmp(p, "mbim") == 0 || strcmp(p, "ncm") == 0 ||
             strcmp(p, "wwan") == 0 || strcmp(p, "modemmanager") == 0 || strcmp(p, "3g") == 0 ||
             strcmp(p, "lte") == 0 || strcmp(p, "gobinet") == 0) {
        strcpy(st->wan_mode, "蜂窝网络");
    } else if (strcmp(matched_sec, "tethering") == 0) {
        strcpy(st->wan_mode, "USB 共享");
    } else {
        strcpy(st->wan_mode, "DHCP 动态");
    }
}

static void poll_nat_json(mf_state_t *st) {
    char wan_ip[48] = "";
    char pub_ip[48] = "";
    char *buf = read_file_buf("/tmp/maofan-nat.json", 16384, NULL);
    if (buf) {
        if (!json_get_str(buf, "type", st->nat_type, sizeof(st->nat_type))) {
            strcpy(st->nat_type, "unknown");
        }
        json_get_str(buf, "wan_ip", wan_ip, sizeof(wan_ip));
        json_get_str(buf, "public_ip", pub_ip, sizeof(pub_ip));
        free(buf);
    }

    if (!st->wan_up) {
        st->ipv4_state = 0;
    } else if (wan_ip[0] && is_public_ipv4(wan_ip) && (!pub_ip[0] || strcmp(wan_ip, pub_ip) == 0)) {
        st->ipv4_state = 2; /* public IPv4 */
    } else {
        st->ipv4_state = 1; /* private / CGNAT IPv4 */
    }

    detect_wan_mode(st);

    /* Active conntrack sessions from /proc/sys/net/netfilter/nf_conntrack_count */
    uint64_t ct = 0;
    if (read_u64_file("/proc/sys/net/netfilter/nf_conntrack_count", &ct)) {
        st->active_conns = (int)ct;
    }

    /* Check global unicast IPv6 (2000::/3, scope=00) from /proc/net/if_inet6 */
    st->has_ipv6 = false;
    FILE *fp = fopen("/proc/net/if_inet6", "r");
    if (fp) {
        char line[160];
        while (fgets(line, sizeof(line), fp)) {
            char hex[40], dev[32];
            unsigned int idx = 0, plen = 0, scope = 0, flags = 0;
            if (sscanf(line, "%39s %x %x %x %x %31s", hex, &idx, &plen, &scope, &flags, dev) == 6) {
                if (scope == 0 && strcmp(dev, "lo") != 0 && (hex[0] == '2' || hex[0] == '3')) {
                    st->has_ipv6 = true;
                    break;
                }
            }
        }
        fclose(fp);
    }

    /* System uptime from /proc/uptime */
    fp = fopen("/proc/uptime", "r");
    if (fp) {
        double up = 0.0;
        if (fscanf(fp, "%lf", &up) == 1 && up > 0.0) {
            st->uptime_sec = (uint64_t)up;
        }
        fclose(fp);
    }
}

static void poll_cpu_mem_flash_temp(mf_state_t *st) {
    /* CPU % via /proc/stat */
    FILE *fp = fopen("/proc/stat", "r");
    if (fp) {
        unsigned long long u=0, n=0, s=0, id=0, io=0, irq=0, sirq=0, steal=0;
        if (fscanf(fp, "cpu %llu %llu %llu %llu %llu %llu %llu %llu",
                   &u, &n, &s, &id, &io, &irq, &sirq, &steal) >= 4) {
            uint64_t idle = id + io;
            uint64_t total = u + n + s + id + io + irq + sirq + steal;
            if (st->has_prev_cpu && total > st->prev_cpu_total) {
                uint64_t dt = total - st->prev_cpu_total;
                uint64_t di = idle >= st->prev_cpu_idle ? idle - st->prev_cpu_idle : 0;
                int pct = (int)(((dt - di) * 100ULL + dt / 2) / dt);
                if (pct < 0) pct = 0;
                if (pct > 100) pct = 100;
                st->cpu_pct = pct;
            }
            st->prev_cpu_total = total;
            st->prev_cpu_idle = idle;
            st->has_prev_cpu = true;
        }
        fclose(fp);
    }

    /* Memory % via /proc/meminfo */
    fp = fopen("/proc/meminfo", "r");
    if (fp) {
        char line[128];
        uint64_t mem_total = 0, mem_avail = 0, mem_free = 0, buffers = 0, cached = 0;
        while (fgets(line, sizeof(line), fp)) {
            unsigned long long v = 0;
            if (sscanf(line, "MemTotal: %llu kB", &v) == 1) mem_total = v;
            else if (sscanf(line, "MemAvailable: %llu kB", &v) == 1) mem_avail = v;
            else if (sscanf(line, "MemFree: %llu kB", &v) == 1) mem_free = v;
            else if (sscanf(line, "Buffers: %llu kB", &v) == 1) buffers = v;
            else if (sscanf(line, "Cached: %llu kB", &v) == 1) cached = v;
        }
        fclose(fp);
        if (mem_total > 0) {
            if (mem_avail == 0) mem_avail = mem_free + buffers + cached;
            if (mem_avail > mem_total) mem_avail = mem_total;
            st->mem_pct = (int)(((mem_total - mem_avail) * 100ULL + mem_total / 2) / mem_total);
        }
    }

    /* Flash % via statvfs("/overlay") or "/" */
    struct statvfs sv;
    if (statvfs("/overlay", &sv) != 0) {
        if (statvfs("/", &sv) != 0) memset(&sv, 0, sizeof(sv));
    }
    if (sv.f_blocks > 0) {
        uint64_t used = sv.f_blocks - sv.f_bavail;
        st->flash_pct = (int)((used * 100ULL + sv.f_blocks / 2) / sv.f_blocks);
        if (st->flash_pct < 0) st->flash_pct = 0;
        if (st->flash_pct > 100) st->flash_pct = 100;
    }

    /* CPU Temperature */
    uint64_t t_milli = 0;
    if (read_u64_file("/sys/class/thermal/thermal_zone0/temp", &t_milli)) {
        st->cpu_temp = (int)((t_milli + 500) / 1000);
    }
}

static bool config_has_option_1(const char *path, const char *opt) {
    char *buf = read_file_buf(path, 16384, NULL);
    if (!buf) return false;
    bool found = false;
    const char *p = buf;
    size_t olen = strlen(opt);
    while ((p = strstr(p, opt)) != NULL) {
        const char *q = p + olen;
        while (*q == ' ' || *q == '\t' || *q == '\'' || *q == '"') q++;
        if (*q == '1') { found = true; break; }
        p += olen;
    }
    free(buf);
    return found;
}

static int parse_mwctl_temp(const char *iface) {
    char cmd[96];
    snprintf(cmd, sizeof(cmd), "/usr/sbin/mwctl %s stat 2>/dev/null", iface);
    FILE *fp = popen(cmd, "r");
    if (!fp) return -1;
    char line[256];
    int temp = -1;
    while (fgets(line, sizeof(line), fp)) {
        const char *p = strstr(line, "CurrentTemperature");
        if (p) {
            const char *eq = strchr(p, '=');
            if (eq) {
                int v = atoi(eq + 1);
                if (v > 0 && v < 140) temp = v;
            }
        }
    }
    pclose(fp);
    return temp;
}

static void str_tolower_copy(char *dst, size_t dsz, const char *src) {
    size_t i = 0;
    while (src && src[i] && i + 1 < dsz) {
        dst[i] = (char)tolower((unsigned char)src[i]);
        i++;
    }
    dst[i] = '\0';
}

static bool parse_uci_option_line(const char *line, char *key_out, size_t ksz, char *val_out, size_t vsz) {
    const char *s = line;
    while (*s == ' ' || *s == '\t') s++;
    if (strncmp(s, "option ", 7) != 0) return false;
    s += 7;
    while (*s == ' ' || *s == '\t') s++;
    size_t ki = 0;
    while (*s && !isspace((unsigned char)*s) && ki + 1 < ksz) key_out[ki++] = *s++;
    key_out[ki] = '\0';
    if (!ki) return false;
    while (*s == ' ' || *s == '\t') s++;
    if (!*s || *s == '\r' || *s == '\n' || *s == '#') { val_out[0] = '\0'; return true; }

    /* Full POSIX/UCI shell-concatenated quoting: handles 'Tom'\''s Home', "a\"b", unquoted tokens */
    size_t vi = 0;
    size_t last_nonspace_len = 0;
    bool had_quote = false;
    while (*s && *s != '\r' && *s != '\n' && vi + 1 < vsz) {
        if (*s == '\'') {
            had_quote = true;
            s++;
            while (*s && *s != '\'' && *s != '\r' && *s != '\n' && vi + 1 < vsz) {
                val_out[vi++] = *s++;
            }
            if (*s == '\'') s++;
            last_nonspace_len = vi;
        } else if (*s == '"') {
            had_quote = true;
            s++;
            while (*s && *s != '"' && *s != '\r' && *s != '\n' && vi + 1 < vsz) {
                if (*s == '\\' && s[1] && s[1] != '\r' && s[1] != '\n') s++;
                val_out[vi++] = *s++;
            }
            if (*s == '"') s++;
            last_nonspace_len = vi;
        } else if (*s == '\\' && s[1] && s[1] != '\r' && s[1] != '\n') {
            had_quote = true;
            s++;
            val_out[vi++] = *s++;
            last_nonspace_len = vi;
        } else if (*s == '#' && (vi == 0 || isspace((unsigned char)s[-1]))) {
            break;
        } else if (isspace((unsigned char)*s)) {
            if (had_quote) {
                /* In UCI, whitespace after a quoted token ends the option value (trailing comment/spaces) */
                break;
            }
            val_out[vi++] = *s++;
        } else {
            val_out[vi++] = *s++;
            last_nonspace_len = vi;
        }
    }
    if (!had_quote) {
        vi = last_nonspace_len;
    }
    val_out[vi] = '\0';
    return true;
}

static void qr_escape_wifi(const char *src, char *dst, size_t dsz) {
    size_t j = 0;
    for (size_t i = 0; src[i] && j + 2 < dsz; i++) {
        char c = src[i];
        if (c == '\\' || c == ';' || c == ',' || c == ':' || c == '"') {
            dst[j++] = '\\';
        }
        dst[j++] = c;
    }
    dst[j] = '\0';
}

static void update_wifi_qr_slot(mf_wifi_qr_t *slot, const char *band,
                                const char *ssid, const char *pass, bool open_net) {
    if (slot->valid && slot->qr_ok &&
        strcmp(slot->ssid, ssid) == 0 &&
        strcmp(slot->pass, pass) == 0 &&
        slot->open_net == open_net) {
        return; /* unchanged -> skip QR recompute */
    }
    snprintf(slot->band, sizeof(slot->band), "%s", band);
    snprintf(slot->ssid, sizeof(slot->ssid), "%s", ssid);
    snprintf(slot->pass, sizeof(slot->pass), "%s", pass);
    slot->open_net = open_net;
    slot->valid = true;

    char esc_s[140], esc_p[140], payload[320];
    qr_escape_wifi(ssid, esc_s, sizeof(esc_s));
    if (open_net || !pass[0]) {
        snprintf(payload, sizeof(payload), "WIFI:T:nopass;S:%s;;", esc_s);
    } else {
        qr_escape_wifi(pass, esc_p, sizeof(esc_p));
        snprintf(payload, sizeof(payload), "WIFI:T:WPA;S:%s;P:%s;;", esc_s, esc_p);
    }
    slot->qr_ok = qr_encode_text(payload, &slot->qr);
}

typedef struct {
    char name[32];
    int band; /* 0=unknown, 2=2.4G, 5=5G */
    bool disabled;
} uci_wdev_t;

static void flush_wifi_iface(mf_state_t *st, const uci_wdev_t *devs, int dev_cnt,
                             bool in_iface, const char *sec, const char *device,
                             const char *mode, const char *network, const char *ifname,
                             const char *ssid, const char *key, const char *enc,
                             bool disabled, bool guest, bool hidden,
                             bool *got5, bool *got2) {
    if (!in_iface || !ssid[0] || disabled || guest || hidden) return;
    if (mode[0] && strcmp(mode, "ap") != 0) return;
    if (network[0] && strcmp(network, "lan") != 0) return;
    if (strncmp(sec, "guest", 5) == 0 || strncmp(sec, "iot", 3) == 0 ||
        strncmp(sec, "bbss", 4) == 0 || strncmp(sec, "bsta", 4) == 0 ||
        strncmp(sec, "wlanmld", 7) == 0 || strncmp(ssid, "bh-", 3) == 0) {
        return;
    }

    int band = 0;
    for (int i = 0; i < dev_cnt; i++) {
        if (strcmp(devs[i].name, device) == 0) {
            if (devs[i].disabled) return;
            band = devs[i].band;
            break;
        }
    }
    if (band == 0) {
        if (strncmp(ifname, "rai", 3) == 0 || strstr(sec, "5g") || strstr(sec, "5G") || strstr(ssid, "5G")) band = 5;
        else if (strncmp(ifname, "ra0", 3) == 0 || strstr(sec, "2g") || strstr(sec, "2G")) band = 2;
        else band = *got5 ? 2 : 5;
    }

    bool open_net = (!enc[0] || strcmp(enc, "none") == 0 || strcmp(enc, "owe") == 0 || !key[0]);
    if (band == 5 && !*got5) {
        update_wifi_qr_slot(&st->wifi_qr[0], "5G", ssid, key, open_net);
        *got5 = true;
    } else if (band == 2 && !*got2) {
        update_wifi_qr_slot(&st->wifi_qr[1], "2.4G", ssid, key, open_net);
        *got2 = true;
    }
}

static void poll_wifi_qr_config(mf_state_t *st) {
    FILE *fp = fopen("/etc/config/wireless", "r");
    if (!fp) return;

    uci_wdev_t devs[8];
    int dev_cnt = 0;
    char line[320];

    /* Pass 1: discover wifi-device bands and disabled state */
    int cur_dev = -1;
    while (fgets(line, sizeof(line), fp)) {
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (strncmp(s, "config ", 7) == 0) {
            cur_dev = -1;
            char typ[32] = "", name[32] = "";
            if (sscanf(s + 7, "%31s %31s", typ, name) >= 2 && strcmp(typ, "wifi-device") == 0 && dev_cnt < 8) {
                char *q = name;
                if (*q == '\'' || *q == '"') q++;
                size_t l = strlen(q);
                while (l > 0 && (q[l - 1] == '\'' || q[l - 1] == '"')) q[--l] = '\0';
                cur_dev = dev_cnt++;
                memset(&devs[cur_dev], 0, sizeof(devs[cur_dev]));
                snprintf(devs[cur_dev].name, sizeof(devs[cur_dev].name), "%s", q);
            }
        } else if (cur_dev >= 0) {
            char k[32], v[96];
            if (parse_uci_option_line(s, k, sizeof(k), v, sizeof(v))) {
                if (strcmp(k, "band") == 0) {
                    if (v[0] == '5') devs[cur_dev].band = 5;
                    else if (v[0] == '2') devs[cur_dev].band = 2;
                } else if (strcmp(k, "channel") == 0 && devs[cur_dev].band == 0) {
                    int ch = atoi(v);
                    if (ch > 14) devs[cur_dev].band = 5;
                    else if (ch >= 1) devs[cur_dev].band = 2;
                } else if (strcmp(k, "disabled") == 0 && strcmp(v, "1") == 0) {
                    devs[cur_dev].disabled = true;
                }
            }
        }
    }

    /* Pass 2: pick primary enabled LAN APs for 5G ([0]) and 2.4G ([1]) */
    rewind(fp);
    bool in_iface = false;
    char sec[32] = "", device[32] = "", mode[16] = "", network[24] = "", ifname[24] = "";
    char ssid[68] = "", key[68] = "", enc[32] = "";
    bool disabled = false, guest = false, hidden = false;
    bool got5 = false, got2 = false;

    while (fgets(line, sizeof(line), fp)) {
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (strncmp(s, "config ", 7) == 0) {
            flush_wifi_iface(st, devs, dev_cnt, in_iface, sec, device, mode, network, ifname,
                             ssid, key, enc, disabled, guest, hidden, &got5, &got2);
            in_iface = false;
            sec[0] = device[0] = mode[0] = network[0] = ifname[0] = ssid[0] = key[0] = enc[0] = '\0';
            disabled = guest = hidden = false;
            char typ[32] = "", name[32] = "";
            if (sscanf(s + 7, "%31s %31s", typ, name) >= 1 && strcmp(typ, "wifi-iface") == 0) {
                in_iface = true;
                char *q = name;
                if (*q == '\'' || *q == '"') q++;
                size_t l = strlen(q);
                while (l > 0 && (q[l - 1] == '\'' || q[l - 1] == '"')) q[--l] = '\0';
                snprintf(sec, sizeof(sec), "%s", q);
            }
        } else if (in_iface) {
            char k[32], v[96];
            if (parse_uci_option_line(s, k, sizeof(k), v, sizeof(v))) {
                if (strcmp(k, "device") == 0) snprintf(device, sizeof(device), "%s", v);
                else if (strcmp(k, "mode") == 0) snprintf(mode, sizeof(mode), "%s", v);
                else if (strcmp(k, "network") == 0) snprintf(network, sizeof(network), "%s", v);
                else if (strcmp(k, "ifname") == 0) snprintf(ifname, sizeof(ifname), "%s", v);
                else if (strcmp(k, "ssid") == 0) snprintf(ssid, sizeof(ssid), "%s", v);
                else if (strcmp(k, "key") == 0 || strcmp(k, "sae_password") == 0) snprintf(key, sizeof(key), "%s", v);
                else if (strcmp(k, "encryption") == 0) snprintf(enc, sizeof(enc), "%s", v);
                else if (strcmp(k, "disabled") == 0) disabled = (strcmp(v, "1") == 0);
                else if (strcmp(k, "guest") == 0) guest = (strcmp(v, "1") == 0);
                else if (strcmp(k, "hidden") == 0) hidden = (strcmp(v, "1") == 0);
            }
        }
    }
    flush_wifi_iface(st, devs, dev_cnt, in_iface, sec, device, mode, network, ifname,
                     ssid, key, enc, disabled, guest, hidden, &got5, &got2);
    fclose(fp);

    if (!got5) st->wifi_qr[0].valid = false;
    if (!got2) st->wifi_qr[1].valid = false;
}

static const char *json_find_obj_end(const char *open_brace) {
    if (!open_brace || *open_brace != '{') return NULL;
    int depth = 0;
    bool in_str = false;
    for (const char *p = open_brace; *p; p++) {
        if (in_str) {
            if (*p == '\\' && p[1]) { p++; continue; }
            if (*p == '"') in_str = false;
            continue;
        }
        if (*p == '"') in_str = true;
        else if (*p == '{') depth++;
        else if (*p == '}') {
            if (--depth == 0) return p;
        }
    }
    return NULL;
}

static const char *find_in_range(const char *start, const char *end, const char *needle) {
    if (!start || !end || start >= end || !needle || !needle[0]) return NULL;
    const char *p = strstr(start, needle);
    if (!p || p >= end) return NULL;
    return p;
}

static void clean_client_hostname(char *dst, size_t dsz, const char *src) {
    snprintf(dst, dsz, "%s", src ? src : "");
    size_t l = strlen(dst);
    if (l > 4 && strcmp(dst + l - 4, ".lan") == 0) dst[l - 4] = '\0';
}

static int cmp_clients_desc(const void *a, const void *b) {
    const mf_client_t *ca = (const mf_client_t *)a;
    const mf_client_t *cb = (const mf_client_t *)b;
    float ra = ca->rx_bps + ca->tx_bps;
    float rb = cb->rx_bps + cb->tx_bps;
    if (rb > ra + 1.0f) return 1;
    if (ra > rb + 1.0f) return -1;
    if (cb->today_bytes > ca->today_bytes) return 1;
    if (ca->today_bytes > cb->today_bytes) return -1;
    return strcmp(ca->ip, cb->ip);
}

static void poll_online_clients(mf_state_t *st) {
    mf_client_t list[MAX_CLIENTS];
    int cnt = 0;
    int total_online = 0;

    /* 1. Active LAN clients from /proc/net/arp (flags 0x2 on br-lan) */
    FILE *fp = fopen("/proc/net/arp", "r");
    if (!fp) return;
    char line[256];
    if (fgets(line, sizeof(line), fp)) {
        while (fgets(line, sizeof(line), fp)) {
            char ip[64], hw[16], flags[16], mac[32], mask[16], dev[32];
            if (sscanf(line, "%63s %15s %15s %31s %15s %31s",
                       ip, hw, flags, mac, mask, dev) == 6) {
                if (strncmp(dev, "br-lan", 6) == 0 && strcmp(flags, "0x2") == 0) {
                    char lmac[20];
                    str_tolower_copy(lmac, sizeof(lmac), mac);
                    if (strcmp(lmac, "00:00:00:00:00:00") == 0) continue;
                    bool dup = false;
                    for (int j = 0; j < cnt; j++) {
                        if (strcmp(list[j].mac, lmac) == 0) { dup = true; break; }
                    }
                    if (!dup) {
                        total_online++;
                        if (cnt < MAX_CLIENTS) {
                            memset(&list[cnt], 0, sizeof(list[cnt]));
                            snprintf(list[cnt].mac, sizeof(list[cnt].mac), "%s", lmac);
                            snprintf(list[cnt].ip, sizeof(list[cnt].ip), "%s", ip);
                            snprintf(list[cnt].name, sizeof(list[cnt].name), "%s", ip);
                            cnt++;
                        }
                    }
                }
            }
        }
    }
    fclose(fp);
    st->online_clients = total_online;

    if (cnt == 0) {
        st->client_count = 0;
        return;
    }

    /* 2. Friendly names from /tmp/dhcp.leases */
    fp = fopen("/tmp/dhcp.leases", "r");
    if (fp) {
        while (fgets(line, sizeof(line), fp)) {
            char ts[32], mac[32], ip[32], host[64];
            if (sscanf(line, "%31s %31s %31s %63s", ts, mac, ip, host) == 4 && strcmp(host, "*") != 0) {
                char lmac[20], clean[40];
                str_tolower_copy(lmac, sizeof(lmac), mac);
                clean_client_hostname(clean, sizeof(clean), host);
                if (text_all_glyphs_present(&font_13, clean)) {
                    for (int i = 0; i < cnt; i++) {
                        if (strcmp(list[i].mac, lmac) == 0) {
                            snprintf(list[i].name, sizeof(list[i].name), "%s", clean);
                            break;
                        }
                    }
                }
            }
        }
        fclose(fp);
    }

    /* 3. Per-client today bytes, access badge, 24h hourly buckets & known_clients from /tmp/maofan-daily.json */
    char *dbuf = read_file_buf("/tmp/maofan-daily.json", 524288, NULL);
    if (dbuf) {
        char today[16] = "";
        json_get_str(dbuf, "today", today, sizeof(today));
        const char *day_obj = NULL, *day_end = NULL;
        if (today[0]) {
            const char *ds = strstr(dbuf, "\"days\"");
            const char *ds_ob = ds ? strchr(ds, '{') : NULL;
            const char *ds_end = ds_ob ? json_find_obj_end(ds_ob) : NULL;
            char dkey[24];
            snprintf(dkey, sizeof(dkey), "\"%s\"", today);
            const char *dk = find_in_range(ds_ob, ds_end, dkey);
            day_obj = dk ? strchr(dk, '{') : NULL;
            day_end = day_obj ? json_find_obj_end(day_obj) : NULL;
        }
        const char *kc_s = strstr(dbuf, "\"known_clients\"");
        const char *kc_obj = kc_s ? strchr(kc_s, '{') : NULL;
        const char *kc_end = kc_obj ? json_find_obj_end(kc_obj) : NULL;

        for (int i = 0; i < cnt; i++) {
            char mkey[24];
            snprintf(mkey, sizeof(mkey), "\"%s\"", list[i].mac);
            if (day_obj && day_end) {
                const char *mp = find_in_range(day_obj, day_end, mkey);
                const char *lb = mp ? strchr(mp, '[') : NULL;
                if (lb && lb < day_end && (size_t)(lb - mp) < 32) {
                    char *end = NULL;
                    double rx = strtod(lb + 1, &end);
                    if (end && end < day_end) {
                        while (*end == ',' || *end == ' ') end++;
                        double tx = strtod(end, NULL);
                        if (rx >= 0 && tx >= 0) {
                            list[i].today_rx = (uint64_t)rx;
                            list[i].today_tx = (uint64_t)tx;
                            list[i].today_bytes = (uint64_t)(rx + tx);
                        }
                    }
                }
            }
            if (kc_obj && kc_end) {
                const char *mp = find_in_range(kc_obj, kc_end, mkey);
                const char *ob = mp ? strchr(mp, '{') : NULL;
                const char *cb = (ob && ob < kc_end) ? json_find_obj_end(ob) : NULL;
                if (ob && cb && cb <= kc_end && (size_t)(cb - ob) < 512) {
                    char tmp[512];
                    size_t nlen = (size_t)(cb - ob + 1);
                    memcpy(tmp, ob, nlen);
                    tmp[nlen] = '\0';
                    if (strcmp(list[i].name, list[i].ip) == 0) {
                        char kn[48] = "";
                        if (json_get_str(tmp, "name", kn, sizeof(kn))) {
                            char clean[40];
                            clean_client_hostname(clean, sizeof(clean), kn);
                            if (text_all_glyphs_present(&font_13, clean)) {
                                snprintf(list[i].name, sizeof(list[i].name), "%s", clean);
                            }
                        }
                    }
                    char acc[32] = "";
                    if (json_get_str(tmp, "access", acc, sizeof(acc))) {
                        if (strstr(acc, "6 GHz")) strcpy(list[i].access, "6G");
                        else if (strstr(acc, "5 GHz")) strcpy(list[i].access, "5G");
                        else if (strstr(acc, "2.4 GHz")) strcpy(list[i].access, "2.4G");
                        else if (strstr(acc, "有线")) strcpy(list[i].access, "有线");
                    }
                }
            }
        }
        free(dbuf);
    }

    /* 4. Custom printable device names from /etc/config/maofan (highest priority) */
    fp = fopen("/etc/config/maofan", "r");
    if (fp) {
        bool in_dev = false;
        char dmac[24] = "", dname[48] = "";
        while (fgets(line, sizeof(line), fp)) {
            char *s = line;
            while (*s == ' ' || *s == '\t') s++;
            if (strncmp(s, "config ", 7) == 0) {
                if (in_dev && dmac[0] && dname[0] && text_all_glyphs_present(&font_13, dname)) {
                    for (int i = 0; i < cnt; i++) {
                        if (strcmp(list[i].mac, dmac) == 0) {
                            snprintf(list[i].name, sizeof(list[i].name), "%s", dname);
                            break;
                        }
                    }
                }
                in_dev = false;
                dmac[0] = dname[0] = '\0';
                char typ[24] = "";
                if (sscanf(s + 7, "%23s", typ) == 1 && strcmp(typ, "device") == 0) in_dev = true;
            } else if (in_dev) {
                char k[24], v[64];
                if (parse_uci_option_line(s, k, sizeof(k), v, sizeof(v))) {
                    if (strcmp(k, "mac") == 0) str_tolower_copy(dmac, sizeof(dmac), v);
                    else if (strcmp(k, "name") == 0) snprintf(dname, sizeof(dname), "%s", v);
                }
            }
        }
        if (in_dev && dmac[0] && dname[0] && text_all_glyphs_present(&font_13, dname)) {
            for (int i = 0; i < cnt; i++) {
                if (strcmp(list[i].mac, dmac) == 0) {
                    snprintf(list[i].name, sizeof(list[i].name), "%s", dname);
                    break;
                }
            }
        }
        fclose(fp);
    }

    /* 5. Live per-client rx/tx rates from /tmp/maofan-history.json ("devices" object) */
    char *hbuf = read_file_buf("/tmp/maofan-history.json", 196608, NULL);
    if (hbuf) {
        const char *devs_s = strstr(hbuf, "\"devices\"");
        const char *devs_obj = devs_s ? strchr(devs_s, '{') : NULL;
        const char *devs_end = devs_obj ? json_find_obj_end(devs_obj) : NULL;
        if (devs_obj && devs_end) {
            for (int i = 0; i < cnt; i++) {
                char mkey[24];
                snprintf(mkey, sizeof(mkey), "\"%s\"", list[i].mac);
                const char *mp = find_in_range(devs_obj, devs_end, mkey);
                const char *ob = mp ? strchr(mp, '{') : NULL;
                if (ob && ob < devs_end && (size_t)(ob - mp) < 32) {
                    char head[96];
                    size_t hlen = 0;
                    while (ob + hlen < devs_end && ob[hlen] && ob[hlen] != '}' && hlen + 1 < sizeof(head)) hlen++;
                    memcpy(head, ob, hlen);
                    head[hlen] = '\0';
                    double rx = 0, tx = 0;
                    if (json_get_double(head, "rx", &rx) && rx >= 0) list[i].rx_bps = (float)rx;
                    if (json_get_double(head, "tx", &tx) && tx >= 0) list[i].tx_bps = (float)tx;
                }
            }
        }
        free(hbuf);
    }

    qsort(list, (size_t)cnt, sizeof(list[0]), cmp_clients_desc);
    memcpy(st->clients, list, sizeof(list[0]) * (size_t)cnt);
    st->client_count = cnt;
}

static bool is_safe_iface_name(const char *s) {
    if (!s || !s[0] || strlen(s) > 20) return false;
    for (const char *p = s; *p; p++) {
        if (!isalnum((unsigned char)*p) && *p != '_' && *p != '-' && *p != '.') return false;
    }
    return true;
}

static bool is_safe_mac_str(const char *s) {
    if (!s || strlen(s) != 17) return false;
    for (int i = 0; i < 17; i++) {
        if ((i % 3) == 2) {
            if (s[i] != ':') return false;
        } else {
            if (!isxdigit((unsigned char)s[i])) return false;
        }
    }
    return true;
}

static bool is_wireless_netdev(const char *dev) {
    char p1[96], p2[96];
    snprintf(p1, sizeof(p1), "/sys/class/net/%s/wireless", dev);
    snprintf(p2, sizeof(p2), "/sys/class/net/%s/phy80211", dev);
    return (access(p1, F_OK) == 0 || access(p2, F_OK) == 0 || strncmp(dev, "ra", 2) == 0);
}

static bool detail_read_wifi_link_bytes(const char *iface, const char *sta_mac,
                                        uint64_t *rx_out, uint64_t *tx_out) {
    if (!is_safe_iface_name(iface) || !is_safe_mac_str(sta_mac)) return false;
    const char *iw = access("/usr/sbin/iw", X_OK) == 0 ? "/usr/sbin/iw" :
                     (access("/sbin/iw", X_OK) == 0 ? "/sbin/iw" : NULL);
    if (!iw) return false;
    char cmd[128];
    snprintf(cmd, sizeof(cmd), "%s dev %s station get %s 2>/dev/null", iw, iface, sta_mac);
    FILE *fp = popen(cmd, "r");
    if (!fp) return false;
    char line[256];
    bool got_rx = false, got_tx = false;
    unsigned long long sta_rx = 0, sta_tx = 0;
    while (fgets(line, sizeof(line), fp)) {
        char *s = line;
        while (*s == ' ' || *s == '\t') s++;
        if (sscanf(s, "rx bytes: %llu", &sta_rx) == 1) got_rx = true;
        else if (sscanf(s, "tx bytes: %llu", &sta_tx) == 1) got_tx = true;
    }
    pclose(fp);
    if (!got_rx || !got_tx) return false;
    /* AP tx bytes = client download (rx); AP rx bytes = client upload (tx) */
    *rx_out = (uint64_t)sta_tx;
    *tx_out = (uint64_t)sta_rx;
    return true;
}

static void detail_push_hist(mf_state_t *st, float rx_bps, float tx_bps) {
    memmove(st->detail_rx_hist, st->detail_rx_hist + 1, sizeof(float) * (DETAIL_HIST_LEN - 1));
    memmove(st->detail_tx_hist, st->detail_tx_hist + 1, sizeof(float) * (DETAIL_HIST_LEN - 1));
    st->detail_rx_hist[DETAIL_HIST_LEN - 1] = rx_bps > 0.0f ? rx_bps : 0.0f;
    st->detail_tx_hist[DETAIL_HIST_LEN - 1] = tx_bps > 0.0f ? tx_bps : 0.0f;
}

static void detail_seed_history(mf_state_t *st, const char *mac) {
    memset(st->detail_rx_hist, 0, sizeof(st->detail_rx_hist));
    memset(st->detail_tx_hist, 0, sizeof(st->detail_tx_hist));
    if (!mac || !mac[0]) return;

    char *hbuf = read_file_buf("/tmp/maofan-history.json", 196608, NULL);
    if (!hbuf) return;

    double step_sec = 0.0;
    if (!json_get_double(hbuf, "device_interval", &step_sec) || step_sec < 0.5) {
        if (!json_get_double(hbuf, "interval", &step_sec) || step_sec < 0.5) {
            step_sec = 3.0;
        }
    }
    double dev_updated = 0.0;
    if (!json_get_double(hbuf, "device_updated", &dev_updated) || dev_updated <= 0.0) {
        json_get_double(hbuf, "updated", &dev_updated);
    }

    const char *devs_s = strstr(hbuf, "\"devices\"");
    const char *devs_obj = devs_s ? strchr(devs_s, '{') : NULL;
    const char *devs_end = devs_obj ? json_find_obj_end(devs_obj) : NULL;
    if (devs_obj && devs_end) {
        char mkey[24];
        snprintf(mkey, sizeof(mkey), "\"%s\"", mac);
        const char *mp = find_in_range(devs_obj, devs_end, mkey);
        const char *ob = mp ? strchr(mp, '{') : NULL;
        const char *cb = (ob && ob < devs_end) ? json_find_obj_end(ob) : NULL;
        if (ob && cb && cb <= devs_end) {
            if (dev_updated <= 0.0) {
                char dtmp[1024];
                size_t dlen = (size_t)(cb - ob + 1);
                if (dlen < sizeof(dtmp)) {
                    memcpy(dtmp, ob, dlen);
                    dtmp[dlen] = '\0';
                    json_get_double(dtmp, "seen", &dev_updated);
                }
            }
            const char *hs = find_in_range(ob, cb, "\"history\"");
            const char *lb = hs ? strchr(hs, '[') : NULL;
            if (lb && lb < cb && dev_updated > 0.0) {
                float tmp_rx[64], tmp_tx[64];
                int n = 0;
                const char *p = lb + 1;
                while (p < cb && *p && n < 64) {
                    while (p < cb && *p && *p != '[' && *p != ']') p++;
                    if (p >= cb || *p != '[') break;
                    char *end = NULL;
                    double rx = strtod(p + 1, &end);
                    if (!end || end >= cb) break;
                    while (*end == ',' || *end == ' ') end++;
                    double tx = strtod(end, &end);
                    tmp_rx[n] = rx > 0 ? (float)rx : 0.0f;
                    tmp_tx[n] = tx > 0 ? (float)tx : 0.0f;
                    n++;
                    p = end ? end : p + 1;
                    while (p < cb && *p && *p != ']') p++;
                    if (p < cb && *p == ']') p++;
                }
                double now_epoch = (double)time(NULL);
                double base_age = now_epoch - dev_updated;
                if (base_age < 0.0) base_age = 0.0;
                if (n > 0 && base_age <= (double)(DETAIL_HIST_LEN - 1) + 0.5) {
                    if (n == 1) {
                        int slot = DETAIL_HIST_LEN - 1 - (int)(base_age + 0.5);
                        if (slot >= 0 && slot < DETAIL_HIST_LEN) {
                            st->detail_rx_hist[slot] = tmp_rx[0];
                            st->detail_tx_hist[slot] = tmp_tx[0];
                        }
                    } else {
                        for (int s = 0; s < DETAIL_HIST_LEN; s++) {
                            double age_s = (double)(DETAIL_HIST_LEN - 1 - s);
                            double idx_f = (double)(n - 1) - (age_s - base_age) / step_sec;
                            if (idx_f < 0.0 || idx_f > (double)(n - 1)) continue;
                            int lo = (int)floor(idx_f);
                            int hi = lo + 1;
                            if (hi >= n) hi = n - 1;
                            float frac = (float)(idx_f - (double)lo);
                            st->detail_rx_hist[s] = tmp_rx[lo] + (tmp_rx[hi] - tmp_rx[lo]) * frac;
                            st->detail_tx_hist[s] = tmp_tx[lo] + (tmp_tx[hi] - tmp_tx[lo]) * frac;
                        }
                    }
                }
            }
        }
    }
    free(hbuf);
}

static void detail_probe_target(const char *mac, int *mode_out, int *if_cnt_out,
                                char ifaces_out[2][24], char sta_macs_out[2][20]) {
    *mode_out = 0;
    *if_cnt_out = 0;
    memset(ifaces_out, 0, sizeof(char) * 2 * 24);
    memset(sta_macs_out, 0, sizeof(char) * 2 * 20);
    if (!mac || !is_safe_mac_str(mac)) return;

    /* 1. Try Wi-Fi stations (supports both standard MAC and Wi-Fi 7 MLO mld_addr -> link_mac) */
    const char *iwinfo = access("/usr/bin/iwinfo", X_OK) == 0 ? "/usr/bin/iwinfo" :
                         (access("/sbin/iwinfo", X_OK) == 0 ? "/sbin/iwinfo" : NULL);
    DIR *dir = opendir("/sys/class/net/br-lan/brif");
    if (dir && iwinfo) {
        struct dirent *de;
        while ((de = readdir(dir)) != NULL && *if_cnt_out < 2) {
            if (de->d_name[0] == '.' || !is_safe_iface_name(de->d_name)) continue;
            if (!is_wireless_netdev(de->d_name)) continue;
            char cmd[96];
            snprintf(cmd, sizeof(cmd), "%s %s assoclist 2>/dev/null", iwinfo, de->d_name);
            FILE *fp = popen(cmd, "r");
            if (!fp) continue;
            char line[256], cur_link[20] = "";
            bool matched = false;
            while (fgets(line, sizeof(line), fp)) {
                char tok[32];
                if (line[0] != ' ' && line[0] != '\t' && sscanf(line, "%31s", tok) == 1 && is_safe_mac_str(tok)) {
                    str_tolower_copy(cur_link, sizeof(cur_link), tok);
                    if (strcmp(cur_link, mac) == 0) {
                        matched = true;
                        break;
                    }
                } else if (cur_link[0]) {
                    const char *mp = strstr(line, "mld addr:");
                    if (!mp) mp = strstr(line, "MLD addr:");
                    if (mp) {
                        mp += 9;
                        while (*mp == ' ' || *mp == '\t') mp++;
                        if (sscanf(mp, "%31s", tok) == 1 && is_safe_mac_str(tok)) {
                            char lm[20];
                            str_tolower_copy(lm, sizeof(lm), tok);
                            if (strcmp(lm, mac) == 0) {
                                matched = true;
                                break;
                            }
                        }
                    }
                }
            }
            pclose(fp);
            if (matched && cur_link[0]) {
                int idx = (*if_cnt_out)++;
                snprintf(ifaces_out[idx], 24, "%s", de->d_name);
                snprintf(sta_macs_out[idx], 20, "%s", cur_link);
            }
        }
        closedir(dir);
    } else if (dir) {
        closedir(dir);
    }

    if (*if_cnt_out > 0) {
        /* Deterministic order by interface name so topology comparisons are stable */
        if (*if_cnt_out == 2 && strcmp(ifaces_out[0], ifaces_out[1]) > 0) {
            char ti[24], tm[20];
            memcpy(ti, ifaces_out[0], sizeof(ti));
            memcpy(ifaces_out[0], ifaces_out[1], sizeof(ti));
            memcpy(ifaces_out[1], ti, sizeof(ti));
            memcpy(tm, sta_macs_out[0], sizeof(tm));
            memcpy(sta_macs_out[0], sta_macs_out[1], sizeof(tm));
            memcpy(sta_macs_out[1], tm, sizeof(tm));
        }
        *mode_out = 1;
        return;
    }

    /* 2. Try exclusive 1-to-1 wired bridge port via `bridge fdb show br br-lan` */
    FILE *fp = popen("bridge fdb show br br-lan 2>/dev/null", "r");
    if (fp) {
        char line[256];
        char target_port[24] = "";
        int port_mac_cnt = 0;
        char fdb_macs[128][20];
        char fdb_ports[128][24];
        int fdb_n = 0;
        while (fgets(line, sizeof(line), fp) && fdb_n < 128) {
            if (strstr(line, "permanent") || strstr(line, "self")) continue;
            char fmac[32], dev_kw[16], port[32];
            if (sscanf(line, "%31s %15s %31s", fmac, dev_kw, port) == 3 &&
                strcmp(dev_kw, "dev") == 0 && is_safe_mac_str(fmac) && is_safe_iface_name(port)) {
                if (is_wireless_netdev(port)) continue;
                char lm[20];
                str_tolower_copy(lm, sizeof(lm), fmac);
                bool dup = false;
                for (int i = 0; i < fdb_n; i++) {
                    if (strcmp(fdb_macs[i], lm) == 0 && strcmp(fdb_ports[i], port) == 0) { dup = true; break; }
                }
                if (dup) continue;
                snprintf(fdb_macs[fdb_n], sizeof(fdb_macs[fdb_n]), "%s", lm);
                snprintf(fdb_ports[fdb_n], sizeof(fdb_ports[fdb_n]), "%s", port);
                if (strcmp(lm, mac) == 0) {
                    snprintf(target_port, sizeof(target_port), "%s", port);
                }
                fdb_n++;
            }
        }
        pclose(fp);
        if (target_port[0]) {
            for (int i = 0; i < fdb_n; i++) {
                if (strcmp(fdb_ports[i], target_port) == 0) port_mac_cnt++;
            }
            if (port_mac_cnt == 1) {
                *mode_out = 2;
                *if_cnt_out = 1;
                snprintf(ifaces_out[0], 24, "%s", target_port);
            }
        }
    }
}

static bool detail_target_same(const mf_state_t *st, int mode, int if_cnt,
                               char ifaces[2][24], char sta_macs[2][20]) {
    if (st->detail_mode != mode || st->detail_if_cnt != if_cnt) return false;
    for (int i = 0; i < if_cnt; i++) {
        if (strcmp(st->detail_ifaces[i], ifaces[i]) != 0) return false;
        if (mode == 1 && strcmp(st->detail_sta_macs[i], sta_macs[i]) != 0) return false;
    }
    return true;
}

static void detail_resolve_target(mf_state_t *st, const char *mac, bool reset_hist) {
    st->detail_mode = 0;
    st->detail_if_cnt = 0;
    st->detail_has_prev = false;
    st->detail_live_valid = false;
    st->detail_rx_bps = 0.0f;
    st->detail_tx_bps = 0.0f;
    st->detail_last_resolve = mono_now();
    if (!mac || !is_safe_mac_str(mac)) {
        st->detail_mac[0] = '\0';
        if (reset_hist) {
            memset(st->detail_rx_hist, 0, sizeof(st->detail_rx_hist));
            memset(st->detail_tx_hist, 0, sizeof(st->detail_tx_hist));
        }
        return;
    }
    str_tolower_copy(st->detail_mac, sizeof(st->detail_mac), mac);
    if (reset_hist) {
        detail_seed_history(st, st->detail_mac);
    }
    detail_probe_target(st->detail_mac, &st->detail_mode, &st->detail_if_cnt,
                        st->detail_ifaces, st->detail_sta_macs);
}

static void poll_selected_client_1s(mf_state_t *st, const char *selected_mac) {
    if (!selected_mac || !selected_mac[0]) {
        st->detail_mac[0] = '\0';
        st->detail_mode = 0;
        st->detail_has_prev = false;
        st->detail_live_valid = false;
        return;
    }
    double now = mono_now();
    bool newly_selected = (strcmp(st->detail_mac, selected_mac) != 0);
    if (newly_selected) {
        detail_resolve_target(st, selected_mac, true);
    } else if ((now - st->detail_last_resolve) >= 5.0) {
        /* Low-frequency topology recheck: catch MLO 2nd-link join or wired port becoming shared */
        int nm = 0, nc = 0;
        char nif[2][24], nmac[2][20];
        detail_probe_target(st->detail_mac, &nm, &nc, nif, nmac);
        st->detail_last_resolve = now;
        if (!detail_target_same(st, nm, nc, nif, nmac)) {
            st->detail_mode = nm;
            st->detail_if_cnt = nc;
            memcpy(st->detail_ifaces, nif, sizeof(st->detail_ifaces));
            memcpy(st->detail_sta_macs, nmac, sizeof(st->detail_sta_macs));
            st->detail_has_prev = false;
            if (nm == 0) {
                st->detail_live_valid = false;
            }
        }
    }

    if (st->detail_mode == 0 || st->detail_if_cnt <= 0) {
        /* Fallback for shared-switch wired ports: push latest collector sample each tick */
        if (!newly_selected) {
            for (int i = 0; i < st->client_count; i++) {
                if (strcmp(st->clients[i].mac, st->detail_mac) == 0) {
                    detail_push_hist(st, st->clients[i].rx_bps, st->clients[i].tx_bps);
                    break;
                }
            }
        }
        return;
    }

    uint64_t sum_rx = 0, sum_tx = 0;
    bool ok = false;
    if (st->detail_mode == 1) {
        int got = 0;
        for (int i = 0; i < st->detail_if_cnt; i++) {
            uint64_t r = 0, t = 0;
            if (detail_read_wifi_link_bytes(st->detail_ifaces[i], st->detail_sta_macs[i], &r, &t)) {
                sum_rx += r;
                sum_tx += t;
                got++;
            }
        }
        ok = (got == st->detail_if_cnt);
        if (!ok) {
            /* Client may have roamed between 5G/2.4G -> re-resolve without wiping curve */
            detail_resolve_target(st, selected_mac, false);
            return;
        }
    } else if (st->detail_mode == 2) {
        char prx[96], ptx[96];
        /* Router port tx_bytes = client download (rx); port rx_bytes = client upload (tx) */
        snprintf(prx, sizeof(prx), "/sys/class/net/%s/statistics/tx_bytes", st->detail_ifaces[0]);
        snprintf(ptx, sizeof(ptx), "/sys/class/net/%s/statistics/rx_bytes", st->detail_ifaces[0]);
        ok = read_u64_file(prx, &sum_rx) && read_u64_file(ptx, &sum_tx);
    }
    if (!ok) return;

    now = mono_now();
    if (st->detail_has_prev) {
        double dt = now - st->detail_prev_ts;
        if (dt >= 0.25 && dt <= 10.0 && sum_rx >= st->detail_prev_rx && sum_tx >= st->detail_prev_tx) {
            st->detail_rx_bps = (float)(sum_rx - st->detail_prev_rx) / (float)dt;
            st->detail_tx_bps = (float)(sum_tx - st->detail_prev_tx) / (float)dt;
            st->detail_live_valid = true;
            detail_push_hist(st, st->detail_rx_bps, st->detail_tx_bps);
        }
    }
    st->detail_prev_rx = sum_rx;
    st->detail_prev_tx = sum_tx;
    st->detail_prev_ts = now;
    st->detail_has_prev = true;
}

static void poll_slow_system(mf_state_t *st) {
    /* TCP Congestion Control */
    char *cc = read_file_buf("/proc/sys/net/ipv4/tcp_congestion_control", 64, NULL);
    if (cc) {
        size_t i = 0;
        while (cc[i] && !isspace((unsigned char)cc[i]) && i + 1 < sizeof(st->tcp_cc)) {
            st->tcp_cc[i] = (char)toupper((unsigned char)cc[i]);
            i++;
        }
        st->tcp_cc[i] = '\0';
        free(cc);
    }

    /* Hardware Offload (MTK HNAT / fw4 flow_offloading_hw / sw) */
    if (config_has_option_1("/etc/config/mtkhnat", "option enable") ||
        config_has_option_1("/etc/config/firewall", "flow_offloading_hw")) {
        st->hw_offload = 2;
    } else if (config_has_option_1("/etc/config/firewall", "flow_offloading")) {
        st->hw_offload = 1;
    } else {
        st->hw_offload = 0;
    }

    /* FullCone NAT */
    if (config_has_option_1("/etc/config/fullconenat", "option enable") ||
        config_has_option_1("/etc/config/firewall", "fullcone")) {
        st->fullcone = 1;
    } else {
        st->fullcone = 0;
    }

    /* Main Wi-Fi SSID/password QR cache */
    poll_wifi_qr_config(st);

    /* Wi-Fi Temperature: prefer fresh /tmp/maofan-wifi-temp.json (<25s), else direct mwctl */
    bool got_wifi = false;
    struct stat sb;
    if (stat("/tmp/maofan-wifi-temp.json", &sb) == 0 && (time(NULL) - sb.st_mtime) <= 25) {
        char *buf = read_file_buf("/tmp/maofan-wifi-temp.json", 4096, NULL);
        if (buf) {
            const char *p = buf;
            int max_t = -1;
            while ((p = strstr(p, "\"temp\"")) != NULL) {
                p += 6;
                while (*p && (*p == ' ' || *p == ':')) p++;
                int v = atoi(p);
                if (v > max_t && v < 140) max_t = v;
            }
            free(buf);
            if (max_t > 0) {
                st->wifi_temp = max_t;
                got_wifi = true;
            }
        }
    }
    if (!got_wifi && access("/usr/sbin/mwctl", X_OK) == 0) {
        int t1 = parse_mwctl_temp("ra0");
        int t2 = parse_mwctl_temp("rai0");
        int mx = t1 > t2 ? t1 : t2;
        if (mx > 0) st->wifi_temp = mx;
    }
}

static void poll_all(mf_state_t *st, bool force_slow) {
    poll_history_json(st);
    poll_wan_rates_1s(st);
    poll_daily_json(st);
    poll_online_clients(st);
    poll_nat_json(st);
    poll_cpu_mem_flash_temp(st);
    time_t now = time(NULL);
    if (force_slow || now - st->last_slow_poll >= 15) {
        poll_slow_system(st);
        st->last_slow_poll = now;
    }
}

/* =========================================================================
 * Formatting Helpers
 * ========================================================================= */

static void format_rate_bits(float bytes_per_sec, char *num_out, size_t nsz, const char **unit_out) {
    float bits = bytes_per_sec > 0.0f ? bytes_per_sec * 8.0f : 0.0f;
    if (bits >= 1000.0f * 1000.0f * 1000.0f) {
        float v = bits / (1000.0f * 1000.0f * 1000.0f);
        snprintf(num_out, nsz, v >= 10.0f ? "%.1f" : "%.2f", v);
        *unit_out = "Gbps";
    } else if (bits >= 1000.0f * 1000.0f) {
        float v = bits / (1000.0f * 1000.0f);
        if (v >= 100.0f) snprintf(num_out, nsz, "%.0f", v);
        else snprintf(num_out, nsz, "%.1f", v);
        *unit_out = "Mbps";
    } else if (bits >= 1000.0f) {
        float v = bits / 1000.0f;
        if (v >= 100.0f) snprintf(num_out, nsz, "%.0f", v);
        else snprintf(num_out, nsz, "%.1f", v);
        *unit_out = "Kbps";
    } else {
        snprintf(num_out, nsz, "%.0f", bits);
        *unit_out = "bps";
    }
}

static void format_bytes_short(uint64_t b, char *out, size_t sz) {
    double v = (double)b;
    if (v >= 1024.0 * 1024.0 * 1024.0 * 1024.0) {
        snprintf(out, sz, "%.2fT", v / (1024.0 * 1024.0 * 1024.0 * 1024.0));
    } else if (v >= 1024.0 * 1024.0 * 1024.0) {
        double g = v / (1024.0 * 1024.0 * 1024.0);
        snprintf(out, sz, g >= 100.0 ? "%.1fG" : "%.2fG", g);
    } else if (v >= 1024.0 * 1024.0) {
        double m = v / (1024.0 * 1024.0);
        snprintf(out, sz, m >= 100.0 ? "%.0fM" : "%.1fM", m);
    } else if (v >= 1024.0) {
        snprintf(out, sz, "%.0fK", v / 1024.0);
    } else {
        snprintf(out, sz, "%lluB", (unsigned long long)b);
    }
}

/* =========================================================================
 * UI Rendering — MaoFan Screen V6 (172x320 Final Refined MaoFan Dark IPS)
 * ========================================================================= */

static void draw_v6_header(const char *title) {
    draw_text(&font_14, 12, 24, title, RGB(163, 174, 191));
    draw_hline(12, 160, 34, RGB(30, 35, 43), 255);
}

static void draw_page_dots(int active_page) {
    /* 4 centered 4x4px dots, 6px gap -> 10px pitch (centers: 71, 81, 91, 101) */
    float x = 71.0f;
    float y = 308.0f;
    for (int i = 0; i < NUM_PAGES; i++) {
        rgb_t col = (i == active_page) ? RGB(238, 241, 245) : RGB(61, 68, 82);
        draw_circle(x, y, 2.0f, col, 255);
        x += 10.0f;
    }
}

/* Page 0: 实时流量 */
static void draw_rate_block(int y_lbl, int y_val, const char *arrow, const char *label,
                            float bytes_per_sec, rgb_t accent) {
    char num[16];
    const char *unit = "Mbps";
    format_rate_bits(bytes_per_sec, num, sizeof(num), &unit);

    draw_text(&font_13, 12, y_lbl, arrow, accent);
    draw_text(&font_13, 25, y_lbl, label, RGB(139, 149, 165));

    const mf_font_t *vf = &font_38;
    int nw = measure_text(vf, num);
    int uw = measure_text(&font_13, unit);
    if (nw + 5 + uw > 148) {
        vf = &font_30;
        nw = measure_text(vf, num);
    }
    draw_text(vf, 12, y_val, num, accent);
    draw_text(&font_13, 12 + nw + 5, y_val - 1, unit, RGB(124, 134, 150));
}

static void render_page_traffic(const mf_state_t *st, const struct tm *tm_now) {
    (void)tm_now;
    fb_clear(RGB(0, 0, 0));
    draw_v6_header("实时流量");

    /* Download (warm orange #f39c4b) & Upload (MaoFan cyan #3ccae0) */
    draw_rate_block(55,  94, "↓", "下载", st->rx_bps, RGB(243, 156, 75));
    draw_rate_block(120, 159, "↑", "上传", st->tx_bps, RGB(60, 202, 224));

    /* Mid hairline + Dual Waveform with soft translucent area fill */
    draw_hline(12, 160, 175, RGB(30, 35, 43), 255);
    draw_dual_waveform(12, 186, 148, 82, st->rx_hist, st->tx_hist, HIST_LEN,
                       RGB(243, 156, 75), RGB(60, 202, 224));

    /* Footer: Today Total + Online Clients (tappable -> client list) */
    char today_s[24], cli_s[24], bstr[16];
    format_bytes_short(st->today_bytes, bstr, sizeof(bstr));
    snprintf(today_s, sizeof(today_s), "今日 %s", bstr);
    snprintf(cli_s, sizeof(cli_s), "%d 台在线", st->online_clients);
    draw_text(&font_13, 12, 291, today_s, RGB(168, 178, 194));
    int chev_w = measure_text(&font_13, "›");
    draw_text_right(&font_13, 160, 291, "›", RGB(88, 213, 232));
    draw_text_right(&font_13, 160 - chev_w - 3, 291, cli_s, RGB(168, 178, 194));

    draw_page_dots(0);
}

/* Page 1: 网络状态 */
static void render_page_network(const mf_state_t *st) {
    fb_clear(RGB(0, 0, 0));
    draw_v6_header("网络状态");

    const char *nat_big = "检测中";
    rgb_t accent = RGB(139, 149, 165);

    if (!st->wan_up) {
        nat_big = "离线";
        accent = RGB(255, 107, 114);
    } else if (strcmp(st->nat_type, "full-cone") == 0) {
        nat_big = "NAT1";
        accent = RGB(82, 220, 139);
    } else if (strcmp(st->nat_type, "open") == 0) {
        nat_big = "公网";
        accent = RGB(82, 220, 139);
    } else if (strcmp(st->nat_type, "restricted") == 0) {
        nat_big = "NAT2";
        accent = RGB(60, 202, 224);
    } else if (strcmp(st->nat_type, "port-restricted") == 0) {
        nat_big = "NAT3";
        accent = RGB(245, 205, 100);
    } else if (strcmp(st->nat_type, "symmetric") == 0) {
        nat_big = "NAT4";
        accent = RGB(255, 107, 114);
    }

    /* Centered 40px compact Hero NAT (no space, no trailing dot) */
    draw_text_center(&font_40, 86, 86, nat_big, accent);

    /* Centered WAN Access Mode Pill */
    const char *mode_s = (st->wan_up && st->wan_mode[0]) ? st->wan_mode : "未连接";
    int mw = measure_text(&font_14, mode_s);
    int pill_w = mw + 34; /* 11px padL + 6px dot + 6px gap + mw + 11px padR */
    if (pill_w > 148) pill_w = 148;
    int pill_x = 86 - pill_w / 2;
    int pill_y = 99;
    int pill_h = 28;

    if (st->wan_up) {
        /* rgba(60,202,224,0.14) over black = RGB(8,28,31); 1px border rgba(88,213,232,0.28) */
        draw_rrect_grad(pill_x, pill_y, pill_w, pill_h, 14.0f,
                        RGB(8, 28, 31), RGB(8, 28, 31),
                        true, RGB(88, 213, 232), 72);
        draw_circle((float)(pill_x + 14), (float)(pill_y + 14), 3.0f, RGB(60, 202, 224), 255);
        draw_text(&font_14, pill_x + 23, pill_y + 19, mode_s, RGB(88, 213, 232));
    } else {
        draw_rrect_grad(pill_x, pill_y, pill_w, pill_h, 14.0f,
                        RGB(20, 24, 31), RGB(20, 24, 31),
                        true, RGB(126, 136, 153), 64);
        draw_circle((float)(pill_x + 14), (float)(pill_y + 14), 3.0f, RGB(126, 136, 153), 255);
        draw_text(&font_14, pill_x + 23, pill_y + 19, mode_s, RGB(139, 149, 165));
    }

    /* Middle IP Status Row: ● 内网 v4 | ● 无 v6 */
    const char *v4_lbl = st->ipv4_state == 2 ? "公网 v4" : (st->ipv4_state == 1 ? "内网 v4" : "无 v4");
    rgb_t v4_c = st->ipv4_state == 2 ? RGB(82, 220, 139) :
                 (st->ipv4_state == 1 ? RGB(245, 205, 100) : RGB(126, 136, 153));
    const char *v6_lbl = st->has_ipv6 ? "有 v6" : "无 v6";
    rgb_t v6_c = st->has_ipv6 ? RGB(82, 220, 139) : RGB(126, 136, 153);

    int w_v4 = 10 + measure_text(&font_13, v4_lbl);
    int w_v6 = 10 + measure_text(&font_13, v6_lbl);
    int row_w = w_v4 + 16 + w_v6; /* 8px + 1px + 7px */
    int rx0 = 86 - row_w / 2;

    draw_circle((float)(rx0 + 3), 149.0f, 2.8f, v4_c, 255);
    draw_text(&font_13, rx0 + 10, 153, v4_lbl, v4_c);

    int div_x = rx0 + w_v4 + 8;
    draw_vline(div_x, 143, 155, RGB(43, 49, 61), 255);

    int x_v6 = div_x + 8;
    draw_circle((float)(x_v6 + 3), 149.0f, 2.8f, v6_c, 255);
    draw_text(&font_13, x_v6 + 10, 153, v6_lbl, v6_c);

    draw_hline(12, 160, 167, RGB(27, 32, 40), 255);

    /* Bottom 3 Parameter Rows (no left icons, no right dots, ordered short-to-long) */
    rgb_t lbl_c = RGB(139, 149, 165);
    rgb_t sep_c = RGB(22, 26, 33);

    /* Row 1: 活跃连接 */
    char conn_s[16];
    snprintf(conn_s, sizeof(conn_s), "%d", st->active_conns);
    draw_text(&font_14, 12, 196, "活跃连接", lbl_c);
    draw_text_right(&font_14, 160, 196, conn_s, RGB(238, 241, 245));
    draw_hline(12, 160, 212, sep_c, 255);

    /* Row 2: 拥塞控制 */
    draw_text(&font_14, 12, 236, "拥塞控制", lbl_c);
    draw_text_right(&font_14, 160, 236, st->tcp_cc[0] ? st->tcp_cc : "-", RGB(60, 202, 224));
    draw_hline(12, 160, 252, sep_c, 255);

    /* Row 3: 流量加速 */
    const char *hw_s = st->hw_offload == 2 ? "硬件加速" : (st->hw_offload == 1 ? "软件加速" : "未开启");
    rgb_t hw_c = st->hw_offload > 0 ? RGB(82, 220, 139) : RGB(126, 136, 153);
    draw_text(&font_14, 12, 276, "流量加速", lbl_c);
    draw_text_right(&font_14, 160, 276, hw_s, hw_c);

    draw_page_dots(1);
}

/* Page 2: 硬件状态 (Dual 240° 4-tier Thermal Arcs + 3x20 Whole-Bar Tier Segmented Bars) */
static void draw_v6_temp_ring(float cx, float cy, int temp, const char *label) {
    rgb_t c_start = RGB(60, 202, 224);
    rgb_t c_end   = RGB(82, 220, 139);
    rgb_t c_txt   = RGB(82, 220, 139);
    float frac = 0.0f;

    if (temp > 0) {
        frac = clampf((float)(temp - 10) / 75.0f, 0.08f, 1.0f);
        if (temp < 62) {
            c_start = RGB(60, 202, 224);   /* #3ccae0 */
            c_end   = RGB(82, 220, 139);   /* #52dc8b */
            c_txt   = RGB(82, 220, 139);
        } else if (temp <= 74) {
            c_start = RGB(82, 220, 139);   /* #52dc8b */
            c_end   = RGB(245, 205, 100);  /* #f5cd64 */
            c_txt   = RGB(245, 205, 100);
        } else if (temp <= 84) {
            c_start = RGB(245, 205, 100);  /* #f5cd64 */
            c_end   = RGB(243, 156, 75);   /* #f39c4b */
            c_txt   = RGB(243, 156, 75);
        } else {
            c_start = RGB(243, 156, 75);   /* #f39c4b */
            c_end   = RGB(255, 107, 114);  /* #ff6b72 */
            c_txt   = RGB(255, 107, 114);
        }
    }

    draw_arc_gauge(cx, cy, 26.0f, 5.5f, frac, RGB(34, 40, 51), c_start, c_end);

    if (temp > 0) {
        char tstr[12];
        snprintf(tstr, sizeof(tstr), "%d°", temp);
        draw_text_center(&font_18, (int)cx + 2, (int)cy + 6, tstr, c_txt);
    } else {
        draw_text_center(&font_18, (int)cx, (int)cy + 6, "-", RGB(139, 149, 165));
    }
    draw_text_center(&font_13, (int)cx, (int)cy + 34, label, RGB(139, 149, 165));
}

static void draw_v6_seg_bar(int y_lbl, const char *label, int pct) {
    rgb_t lbl_c = RGB(139, 149, 165);
    rgb_t lit_c = RGB(60, 202, 224);   /* 0-69%: #3ccae0 */
    rgb_t val_c = RGB(238, 241, 245);  /* 0-69%: #eef1f5 */
    if (pct >= 85) {
        lit_c = RGB(255, 107, 114);    /* >=85%: #ff6b72 */
        val_c = RGB(255, 107, 114);
    } else if (pct >= 70) {
        lit_c = RGB(245, 205, 100);    /* 70-84%: #f5cd64 */
        val_c = RGB(245, 205, 100);
    }
    rgb_t dim_c = RGB(31, 37, 48);     /* #1f2530 */

    draw_text(&font_14, 12, y_lbl, label, lbl_c);
    char pstr[12];
    snprintf(pstr, sizeof(pstr), "%d%%", pct);
    draw_text_right(&font_14, 160, y_lbl, pstr, val_c);

    /* 20 crisp rounded micro-blocks across x=12..160 (5px wide, 9px tall) */
    const int total_segs = 20;
    int lit_segs = (pct * total_segs + 50) / 100;
    if (pct > 0 && lit_segs < 1) lit_segs = 1;
    if (lit_segs > total_segs) lit_segs = total_segs;

    int by = y_lbl + 10;
    for (int i = 0; i < total_segs; i++) {
        int sx = 12 + (i * 143 + 9) / 19;
        rgb_t c = (i < lit_segs) ? lit_c : dim_c;
        draw_rrect(sx, by, 5, 9, 1.4f, c, false, c);
    }
}

static void render_page_hardware(const mf_state_t *st) {
    fb_clear(RGB(0, 0, 0));
    draw_v6_header("硬件状态");

    /* Top: Dual 240° Thermal Arcs */
    draw_v6_temp_ring(47.0f,  84.0f, st->cpu_temp,  "CPU");
    draw_v6_temp_ring(125.0f, 84.0f, st->wifi_temp, "Wi-Fi");

    /* Bottom: 3 x 20-Segment Whole-Bar Tier Bars */
    draw_v6_seg_bar(158, "CPU",  st->cpu_pct);
    draw_v6_seg_bar(207, "内存", st->mem_pct);
    draw_v6_seg_bar(256, "存储", st->flash_pct);

    draw_page_dots(2);
}

/* Page 3: 云帆 V7 首页时钟 */
static void render_page_desk(const mf_state_t *st, const struct tm *tm_now,
                             int brightness_pct, bool flash_brightness) {
    fb_clear(RGB(0, 0, 0));

    /* Top-left crisp near-white MaoFan Cat Logo + soft-silver 云帆 V7 + optional top-right Wi-Fi QR hint */
    draw_icon(&icon_cat_hdr, 12, 10, RGB(238, 241, 245), 255);
    draw_text(&font_14, 34, 24, "云帆 V7", RGB(163, 174, 191));
    if (!st->disable_wifi_qr) {
        draw_icon(&icon_qr, 144, 11, RGB(163, 174, 191), 255);
    }
    draw_hline(12, 160, 34, RGB(30, 35, 43), 255);

    /* Center Massive 68px Stacked Clock (no orange dot) */
    char hh[8], mm[8];
    snprintf(hh, sizeof(hh), "%02d", tm_now->tm_hour);
    snprintf(mm, sizeof(mm), "%02d", tm_now->tm_min);
    draw_text_center(&font_68, 86, 118, hh, RGB(238, 241, 245));
    draw_text_center(&font_68, 86, 178, mm, RGB(199, 209, 223));

    /* Date & Weekday */
    static const char *wk[] = { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
    char date_str[32];
    snprintf(date_str, sizeof(date_str), "%d月%d日 · %s",
             tm_now->tm_mon + 1, tm_now->tm_mday, wk[tm_now->tm_wday % 7]);
    draw_text_center(&font_14, 86, 209, date_str, RGB(139, 149, 165));

    /* Live Network Status Line */
    const char *st_s = st->wan_up ? "网络正常" : "网络断开";
    rgb_t st_c = st->wan_up ? RGB(82, 220, 139) : RGB(255, 107, 114);
    int sw = measure_text(&font_14, st_s);
    int sx = 86 - (sw + 10) / 2;
    draw_circle((float)(sx + 3), 229.0f, 3.0f, st_c, 255);
    draw_text(&font_14, sx + 10, 234, st_s, st_c);

    /* Bottom Touch Action Bar: ☀ 亮度 | ☾ 息屏 */
    draw_hline(12, 160, 259, RGB(27, 32, 40), 255);
    draw_vline(86, 270, 288, RGB(38, 44, 55), 255);

    rgb_t act_c = RGB(197, 206, 219);
    if (flash_brightness) {
        char btxt[16];
        snprintf(btxt, sizeof(btxt), "%d%%", brightness_pct);
        int bw = measure_text(&font_14, btxt);
        int bx = 46 - (19 + bw) / 2;
        draw_icon(&icon_sun, bx, 271, RGB(245, 205, 100), 255);
        draw_text(&font_14, bx + 19, 284, btxt, RGB(245, 205, 100));
    } else {
        int bw = measure_text(&font_14, "亮度");
        int bx = 46 - (19 + bw) / 2;
        draw_icon(&icon_sun, bx, 271, act_c, 255);
        draw_text(&font_14, bx + 19, 284, "亮度", act_c);
    }

    int slw = measure_text(&font_14, "息屏");
    int slx = 126 - (19 + slw) / 2;
    draw_icon(&icon_moon, slx, 271, act_c, 255);
    draw_text(&font_14, slx + 19, 284, "息屏", act_c);

    draw_page_dots(3);
}

/* =========================================================================
 * Sub-Page Renderers (Client List, Single Client Detail, Wi-Fi QR)
 * ========================================================================= */

static void format_rate_bytes(float bytes_per_sec, char *num_out, size_t nsz, const char **unit_out) {
    float b = bytes_per_sec > 0.0f ? bytes_per_sec : 0.0f;
    if (b >= 1024.0f * 1024.0f * 1024.0f) {
        float v = b / (1024.0f * 1024.0f * 1024.0f);
        snprintf(num_out, nsz, v >= 10.0f ? "%.1f" : "%.2f", v);
        *unit_out = "GB/s";
    } else if (b >= 1024.0f * 1024.0f) {
        float v = b / (1024.0f * 1024.0f);
        if (v >= 100.0f) snprintf(num_out, nsz, "%.0f", v);
        else snprintf(num_out, nsz, "%.1f", v);
        *unit_out = "MB/s";
    } else if (b >= 1024.0f) {
        float v = b / 1024.0f;
        if (v >= 100.0f) snprintf(num_out, nsz, "%.0f", v);
        else snprintf(num_out, nsz, "%.1f", v);
        *unit_out = "KB/s";
    } else {
        snprintf(num_out, nsz, "%.0f", b);
        *unit_out = "B/s";
    }
}

static void format_rate_compact(float bytes_per_sec, char *out, size_t sz) {
    float b = bytes_per_sec > 0.0f ? bytes_per_sec : 0.0f;
    if (b >= 1024.0f * 1024.0f * 1024.0f) {
        snprintf(out, sz, "%.1fG/s", b / (1024.0f * 1024.0f * 1024.0f));
    } else if (b >= 1024.0f * 1024.0f) {
        float v = b / (1024.0f * 1024.0f);
        snprintf(out, sz, v >= 100.0f ? "%.0fM/s" : "%.1fM/s", v);
    } else if (b >= 1024.0f) {
        float v = b / 1024.0f;
        snprintf(out, sz, v >= 10.0f ? "%.0fK/s" : "%.1fK/s", v);
    } else if (b >= 1.0f) {
        snprintf(out, sz, "%.0fB/s", b);
    } else {
        snprintf(out, sz, "0");
    }
}

static void draw_sub_header(const char *title, const char *right_text) {
    draw_text(&font_14, 12, 24, "‹", RGB(88, 213, 232));
    draw_text(&font_14, 24, 24, title, RGB(163, 174, 191));
    if (right_text && right_text[0]) {
        draw_text_right(&font_13, 160, 24, right_text, RGB(126, 136, 153));
    }
    draw_hline(12, 160, 34, RGB(30, 35, 43), 255);
}

static void render_sub_client_list(const mf_state_t *st, int client_page) {
    fb_clear(RGB(0, 0, 0));

    int total = st->client_count;
    int total_pages = total > 0 ? (total + 3) / 4 : 1;
    if (client_page < 0) client_page = 0;
    if (client_page >= total_pages) client_page = total_pages - 1;

    char badge[16];
    if (total_pages > 1) {
        snprintf(badge, sizeof(badge), "%d/%d", client_page + 1, total_pages);
    } else {
        snprintf(badge, sizeof(badge), "%d台", total);
    }
    draw_sub_header("在线设备", badge);

    if (total == 0) {
        draw_text_center(&font_14, 86, 162, "暂无在线设备", RGB(139, 149, 165));
        draw_text_center(&font_13, 86, 302, "轻点顶栏返回", RGB(90, 102, 120));
        return;
    }

    int start = client_page * 4;
    for (int r = 0; r < 4; r++) {
        int idx = start + r;
        if (idx >= total) break;
        const mf_client_t *c = &st->clients[idx];
        int y0 = 38 + r * 56;

        /* Line 1: Device name + subtle right chevron */
        draw_text_ellipsis(&font_14, 12, y0 + 21, 134, c->name, RGB(238, 241, 245));
        draw_text_right(&font_13, 160, y0 + 21, "›", RGB(90, 102, 120));

        /* Line 2: Compact live Download (orange) & Upload (cyan) in aligned columns */
        char rxs[16], txs[16];
        format_rate_compact(c->rx_bps, rxs, sizeof(rxs));
        format_rate_compact(c->tx_bps, txs, sizeof(txs));
        rgb_t rx_c = c->rx_bps >= 125.0f ? RGB(243, 156, 75) : RGB(100, 112, 130);
        rgb_t tx_c = c->tx_bps >= 125.0f ? RGB(60, 202, 224) : RGB(100, 112, 130);

        draw_text(&font_13, 12, y0 + 42, "↓", rx_c);
        draw_text(&font_13, 25, y0 + 42, rxs, rx_c);
        draw_text(&font_13, 88, y0 + 42, "↑", tx_c);
        draw_text(&font_13, 101, y0 + 42, txs, tx_c);

        if (r < 3 && idx + 1 < total) {
            draw_hline(12, 160, y0 + 55, RGB(22, 26, 33), 255);
        }
    }

    /* Bottom Pager Bar */
    draw_hline(12, 160, 268, RGB(27, 32, 40), 255);
    if (total_pages > 1) {
        draw_vline(86, 279, 297, RGB(38, 44, 55), 255);
        rgb_t prev_c = (client_page > 0) ? RGB(197, 206, 219) : RGB(61, 68, 82);
        rgb_t next_c = (client_page + 1 < total_pages) ? RGB(197, 206, 219) : RGB(61, 68, 82);
        draw_text_center(&font_13, 46, 293, "‹ 上一页", prev_c);
        draw_text_center(&font_13, 126, 293, "下一页 ›", next_c);
    } else {
        draw_text_center(&font_13, 86, 293, "轻点设备查看详情", RGB(126, 136, 153));
    }
}

static void draw_client_live_chart(int x, int y, int w, int h,
                                   const float *rx_h, const float *tx_h,
                                   int n, rgb_t rx_c, rgb_t tx_c) {
    if (n < 2) return;
    int y_top = y;
    int y_bot = y + h;

    /* Compute dynamic Y-axis ceiling in Byte/s */
    float max_v = 0.0f;
    for (int i = 0; i < n; i++) {
        if (rx_h[i] > max_v) max_v = rx_h[i];
        if (tx_h[i] > max_v) max_v = tx_h[i];
    }
    float scale_top = max_v < 1024.0f ? 1024.0f : max_v * 1.15f;

    /* Header row: clean left "实时趋势" (live numeric rates are already prominent right above) */
    draw_text(&font_13, x, y_top - 11, "实时趋势", RGB(139, 149, 165));

    /* Subtle horizontal guide lines + baseline */
    draw_hline(x, x + w, y_top, RGB(20, 24, 32), 255);
    draw_hline(x, x + w, y_top + h / 2, RGB(20, 24, 32), 255);
    draw_hline(x, x + w, y_bot, RGB(34, 40, 52), 255);

    /* Subtle 3-point smoothed curve coordinates */
    float px_a[DETAIL_HIST_LEN], rx_y[DETAIL_HIST_LEN], tx_y[DETAIL_HIST_LEN];
    for (int i = 0; i < n; i++) {
        float rl = i > 0 ? rx_h[i - 1] : rx_h[i];
        float rr = i + 1 < n ? rx_h[i + 1] : rx_h[i];
        float tl = i > 0 ? tx_h[i - 1] : tx_h[i];
        float tr = i + 1 < n ? tx_h[i + 1] : tx_h[i];
        float rs = (i == n - 1) ? rx_h[i] : (0.18f * rl + 0.64f * rx_h[i] + 0.18f * rr);
        float ts = (i == n - 1) ? tx_h[i] : (0.18f * tl + 0.64f * tx_h[i] + 0.18f * tr);
        px_a[i] = (float)x + ((float)i * (float)(w - 1)) / (float)(n - 1);
        float fr = clampf(rs / scale_top, 0.0f, 1.0f);
        float ft = clampf(ts / scale_top, 0.0f, 1.0f);
        rx_y[i] = (float)(y_bot - 3) - fr * (float)(h - 7);
        tx_y[i] = (float)(y_bot - 2) - ft * (float)(h - 7);
    }

    /* Seamless 1-pass-per-column gradient area fills */
    for (int layer = 0; layer < 2; layer++) {
        const float *ys = (layer == 0) ? rx_y : tx_y;
        rgb_t col = (layer == 0) ? rx_c : tx_c;
        float top_alpha = (layer == 0) ? 0.24f : 0.16f;
        for (int px = x; px < x + w; px++) {
            float u = ((float)(px - x) * (float)(n - 1)) / (float)(w - 1);
            int hi = (int)u;
            if (hi >= n - 1) hi = n - 2;
            float frac = clampf(u - (float)hi, 0.0f, 1.0f);
            float sy = ys[hi] + (ys[hi + 1] - ys[hi]) * frac;
            int y_start = (int)floorf(sy);
            if (y_start < y_top) y_start = y_top;
            for (int py = y_start; py < y_bot; py++) {
                float depth = clampf(((float)py - sy) / ((float)y_bot - sy + 1.0f), 0.0f, 1.0f);
                float alpha = top_alpha * (1.0f - depth * 0.92f);
                if (py == y_start) alpha *= clampf(((float)py + 1.0f) - sy, 0.0f, 1.0f);
                if (alpha > 0.008f) blend_px(px, py, col, (uint8_t)(alpha * 255.0f + 0.5f));
            }
        }
    }

    /* Crisp anti-aliased curves on top */
    for (int i = 0; i < n - 1; i++) {
        draw_aa_segment(px_a[i], rx_y[i], px_a[i + 1], rx_y[i + 1], 1.0f, rx_c);
        draw_aa_segment(px_a[i], tx_y[i], px_a[i + 1], tx_y[i + 1], 0.85f, tx_c);
    }

    /* Live right-edge endpoint dots */
    draw_circle(px_a[n - 1], tx_y[n - 1], 1.8f, tx_c, 255);
    draw_circle(px_a[n - 1], rx_y[n - 1], 2.2f, rx_c, 255);

    /* Clean X-axis labels: 30s ... 现在 */
    rgb_t tick_c = RGB(110, 123, 144);
    int ly = y_bot + 15;
    draw_text(&font_11, x, ly, "30s", tick_c);
    draw_text_right(&font_11, x + w, ly, "现在", tick_c);
}

static void render_sub_client_detail(const mf_state_t *st, const char *selected_mac,
                                     const struct tm *tm_now) {
    fb_clear(RGB(0, 0, 0));
    draw_sub_header("设备详情", NULL);

    const mf_client_t *c = NULL;
    if (selected_mac && selected_mac[0]) {
        for (int i = 0; i < st->client_count; i++) {
            if (strcmp(st->clients[i].mac, selected_mac) == 0) {
                c = &st->clients[i];
                break;
            }
        }
    }
    if (!c) {
        draw_text_center(&font_14, 86, 162, "设备离线", RGB(139, 149, 165));
        draw_text_center(&font_13, 86, 302, "轻点顶栏返回", RGB(90, 102, 120));
        return;
    }

    /* 1. Device Identity: Name + IP + Access Mode Pill (5G / 2.4G / 有线) */
    draw_text_ellipsis(&font_14, 12, 55, 148, c->name, RGB(238, 241, 245));
    draw_text(&font_13, 12, 76, c->ip, RGB(139, 149, 165));
    if (c->access[0]) {
        int aw = measure_text(&font_11, c->access);
        int pw = aw + 12;
        int ph = 17;
        int px = 160 - pw;
        int py = 62;
        if (strcmp(c->access, "有线") == 0) {
            draw_rrect_grad(px, py, pw, ph, 8.5f,
                            RGB(20, 25, 34), RGB(20, 25, 34),
                            true, RGB(80, 92, 112), 110);
            draw_text_center(&font_11, px + pw / 2, py + 13, c->access, RGB(180, 190, 206));
        } else {
            draw_rrect_grad(px, py, pw, ph, 8.5f,
                            RGB(8, 28, 31), RGB(8, 28, 31),
                            true, RGB(88, 213, 232), 95);
            draw_text_center(&font_11, px + pw / 2, py + 13, c->access, RGB(88, 213, 232));
        }
    }
    draw_hline(12, 160, 87, RGB(30, 35, 43), 255);

    /* 2. Side-by-side Live Download (left) & Upload (right) in Byte/s (MB/s, KB/s, B/s) */
    float live_rx = (st->detail_live_valid && strcmp(st->detail_mac, c->mac) == 0) ? st->detail_rx_bps : c->rx_bps;
    float live_tx = (st->detail_live_valid && strcmp(st->detail_mac, c->mac) == 0) ? st->detail_tx_bps : c->tx_bps;
    char rx_num[16], tx_num[16];
    const char *rx_unit = "MB/s", *tx_unit = "MB/s";
    format_rate_bytes(live_rx, rx_num, sizeof(rx_num), &rx_unit);
    format_rate_bytes(live_tx, tx_num, sizeof(tx_num), &tx_unit);

    rgb_t col_rx = RGB(243, 156, 75);
    rgb_t col_tx = RGB(60, 202, 224);

    draw_vline(86, 96, 141, RGB(30, 35, 43), 255);

    /* Left column: Download (14px arrow + balanced 13px Byte/s unit) */
    draw_text(&font_14, 12, 107, "↓", col_rx);
    draw_text(&font_13, 24, 107, rx_unit, RGB(139, 149, 165));
    const mf_font_t *rf = (measure_text(&font_24, rx_num) <= 68) ? &font_24 : &font_18;
    draw_text(rf, 12, 139, rx_num, col_rx);

    /* Right column: Upload (14px arrow + balanced 13px Byte/s unit) */
    draw_text(&font_14, 92, 107, "↑", col_tx);
    draw_text(&font_13, 104, 107, tx_unit, RGB(139, 149, 165));
    const mf_font_t *tf = (measure_text(&font_24, tx_num) <= 68) ? &font_24 : &font_18;
    draw_text(tf, 92, 139, tx_num, col_tx);

    draw_hline(12, 160, 150, RGB(30, 35, 43), 255);

    /* 3. Live 30-second Scrolling Trend Curve + Top-Right Y-Axis Scale (/s) */
    (void)tm_now;
    draw_client_live_chart(12, 180, 148, 70, st->detail_rx_hist, st->detail_tx_hist,
                           DETAIL_HIST_LEN, col_rx, col_tx);

    /* 4. Bottom Today Split Summary: 今日 ↓ 1.10G   ↑ 150M */
    draw_hline(12, 160, 278, RGB(27, 32, 40), 255);
    char rx_tot[16], tx_tot[16], rx_disp[24], tx_disp[24];
    format_bytes_short(c->today_rx, rx_tot, sizeof(rx_tot));
    format_bytes_short(c->today_tx, tx_tot, sizeof(tx_tot));
    snprintf(rx_disp, sizeof(rx_disp), "↓%s", rx_tot);
    snprintf(tx_disp, sizeof(tx_disp), "↑%s", tx_tot);

    draw_text(&font_13, 12, 303, "今日", RGB(139, 149, 165));
    draw_text(&font_13, 46, 303, rx_disp, col_rx);
    draw_text_right(&font_13, 160, 303, tx_disp, col_tx);
}

static void render_sub_wifi_qr(const mf_state_t *st, int qr_band_idx) {
    fb_clear(RGB(0, 0, 0));
    draw_sub_header("Wi-Fi 扫码", NULL);

    bool has5 = st->wifi_qr[0].valid && st->wifi_qr[0].qr_ok;
    bool has2 = st->wifi_qr[1].valid && st->wifi_qr[1].qr_ok;
    if (!has5 && !has2) {
        draw_text_center(&font_14, 86, 162, "未配置主 Wi-Fi", RGB(139, 149, 165));
        draw_text_center(&font_13, 86, 304, "轻点顶栏返回", RGB(90, 102, 120));
        return;
    }

    bool smart_connect = has5 && has2 &&
                         strcmp(st->wifi_qr[0].ssid, st->wifi_qr[1].ssid) == 0 &&
                         strcmp(st->wifi_qr[0].pass, st->wifi_qr[1].pass) == 0;

    int active_idx = (qr_band_idx == 1 && has2) ? 1 : (has5 ? 0 : 1);
    const mf_wifi_qr_t *slot = &st->wifi_qr[active_idx];

    /* Band Toggle Pills (y = 44..70) */
    if (smart_connect) {
        draw_rrect_grad(38, 44, 96, 26, 13.0f,
                        RGB(8, 28, 31), RGB(8, 28, 31),
                        true, RGB(88, 213, 232), 110);
        draw_text_center(&font_14, 86, 62, "5G / 2.4G", RGB(88, 213, 232));
    } else if (has5 && has2) {
        const char *labels[2] = { "5G", "2.4G" };
        const int xs[2] = { 12, 90 };
        for (int b = 0; b < 2; b++) {
            bool act = (b == active_idx);
            if (act) {
                draw_rrect_grad(xs[b], 44, 70, 26, 13.0f,
                                RGB(8, 28, 31), RGB(8, 28, 31),
                                true, RGB(88, 213, 232), 110);
                draw_text_center(&font_14, xs[b] + 35, 62, labels[b], RGB(88, 213, 232));
            } else {
                draw_rrect_grad(xs[b], 44, 70, 26, 13.0f,
                                RGB(18, 22, 28), RGB(18, 22, 28),
                                true, RGB(43, 49, 61), 120);
                draw_text_center(&font_14, xs[b] + 35, 62, labels[b], RGB(139, 149, 165));
            }
        }
    } else {
        draw_rrect_grad(48, 44, 76, 26, 13.0f,
                        RGB(8, 28, 31), RGB(8, 28, 31),
                        true, RGB(88, 213, 232), 110);
        draw_text_center(&font_14, 86, 62, slot->band, RGB(88, 213, 232));
    }

    /* Crisp 148x148 Pure White QR Card (x=12..160, y=82..230) */
    const int card_x = 12, card_y = 82, card_sz = 148;
    draw_rrect(card_x, card_y, card_sz, card_sz, 10.0f, RGB(255, 255, 255), false, RGB(255, 255, 255));

    int n = slot->qr.size;
    if (n > 0) {
        int scale = (card_sz - 16) / n; /* guarantees >= 8px quiet zone per side */
        if (scale < 2) scale = 2;
        int qr_px = n * scale;
        int ox = card_x + (card_sz - qr_px) / 2;
        int oy = card_y + (card_sz - qr_px) / 2;
        rgb_t blk = RGB(0, 0, 0);
        for (int my = 0; my < n; my++) {
            for (int mx = 0; mx < n; mx++) {
                if (slot->qr.mod[my * n + mx]) {
                    int px0 = ox + mx * scale;
                    int py0 = oy + my * scale;
                    for (int dy = 0; dy < scale; dy++) {
                        for (int dx = 0; dx < scale; dx++) {
                            blend_px(px0 + dx, py0 + dy, blk, 255);
                        }
                    }
                }
            }
        }
    }

    /* SSID & Scan Hint (no plaintext password exposed) */
    char ssid_disp[72];
    if (text_all_glyphs_present(&font_13, slot->ssid)) {
        snprintf(ssid_disp, sizeof(ssid_disp), "%s", slot->ssid);
    } else {
        snprintf(ssid_disp, sizeof(ssid_disp), "%s Wi-Fi", slot->band);
    }
    draw_text_center_ellipsis(&font_13, 86, 260, 158, ssid_disp, RGB(238, 241, 245));
    draw_text_center(&font_13, 86, 294, "轻点顶栏返回", RGB(126, 136, 153));
}

static void render_page(int page, const mf_state_t *st, const struct tm *tm_now,
                        int brightness_pct, bool flash_brightness) {
    switch (page) {
        case 0: render_page_traffic(st, tm_now); break;
        case 1: render_page_network(st); break;
        case 2: render_page_hardware(st); break;
        default: render_page_desk(st, tm_now, brightness_pct, flash_brightness); break;
    }
}

static void render_view(int page, mf_subpage_t subpage, int client_page,
                        const char *selected_mac, int qr_band_idx,
                        const mf_state_t *st, const struct tm *tm_now,
                        int brightness_pct, bool flash_brightness) {
    switch (subpage) {
        case SUB_CLIENT_LIST:
            render_sub_client_list(st, client_page);
            break;
        case SUB_CLIENT_DETAIL:
            render_sub_client_detail(st, selected_mac, tm_now);
            break;
        case SUB_WIFI_QR:
            render_sub_wifi_qr(st, qr_band_idx);
            break;
        default:
            render_page(page, st, tm_now, brightness_pct, flash_brightness);
            break;
    }
}

/* Save current backbuffer as PPM (for visual verification / screenshots) */
static bool save_ppm(const char *path) {
    FILE *fp = fopen(path, "wb");
    if (!fp) return false;
    fprintf(fp, "P6\n%d %d\n255\n", SCR_W, SCR_H);
    uint8_t row[SCR_W * 3];
    for (int y = 0; y < SCR_H; y++) {
        for (int x = 0; x < SCR_W; x++) {
            uint8_t r, g, b;
            unpack565(g_fb[y * SCR_W + x], &r, &g, &b);
            row[x * 3 + 0] = r;
            row[x * 3 + 1] = g;
            row[x * 3 + 2] = b;
        }
        fwrite(row, 1, sizeof(row), fp);
    }
    fclose(fp);
    return true;
}

static void fill_demo_state(mf_state_t *st) {
    memset(st, 0, sizeof(*st));
    st->wan_up = true;
    /* 52.8 Kbps download, 15.0 Kbps upload (matching V6 design mockup) */
    st->rx_bps = 52.8f * 1000.0f / 8.0f;
    st->tx_bps = 15.0f * 1000.0f / 8.0f;
    static const float rx_k[HIST_LEN] = {
        4.2f, 9.5f, 18.0f, 12.0f, 8.4f, 6.2f, 10.5f, 16.0f, 19.2f, 13.0f, 9.8f, 7.5f,
        6.0f, 11.2f, 17.5f, 14.0f, 11.8f, 20.5f, 14.2f, 8.6f, 7.2f, 11.0f, 24.0f, 52.8f
    };
    static const float tx_k[HIST_LEN] = {
        2.1f, 3.0f, 5.2f, 3.8f, 2.5f, 2.2f, 3.1f, 4.0f, 4.8f, 3.5f, 2.9f, 2.4f,
        2.0f, 3.2f, 4.5f, 3.8f, 3.1f, 5.5f, 4.0f, 2.8f, 2.6f, 3.4f, 7.2f, 15.0f
    };
    for (int i = 0; i < HIST_LEN; i++) {
        st->rx_hist[i] = rx_k[i] * 1000.0f / 8.0f;
        st->tx_hist[i] = tx_k[i] * 1000.0f / 8.0f;
    }
    st->today_bytes = (uint64_t)(18.1 * 1024.0 * 1024.0);
    strcpy(st->nat_type, "full-cone");
    strcpy(st->wan_mode, "DHCP 动态");
    st->ipv4_state = 1;
    st->has_ipv6 = false;
    st->active_conns = 60;
    st->hw_offload = 2;
    st->fullcone = 1;
    strcpy(st->tcp_cc, "CUBIC");
    st->cpu_cores = 3;
    st->cpu_pct = 7;
    st->mem_pct = 52;
    st->flash_pct = 17;
    st->cpu_temp = 55;
    st->wifi_temp = 58;
    st->online_clients = 6;

    /* Seed 6 realistic demo clients for sub-page previews */
    static const struct {
        const char *mac, *ip, *name, *access;
        float rx_mbps, tx_mbps;
        double today_rx_mb, today_tx_mb;
    } dcli[6] = {
        { "aa:bb:cc:11:22:01", "192.168.8.101", "MacBook-Air-M3",  "5G",   28.4f,  4.2f, 1126.0, 154.0 },
        { "aa:bb:cc:11:22:02", "192.168.8.102", "iPhone-16-Pro",   "5G",   12.6f,  1.8f,  540.0, 102.5 },
        { "aa:bb:cc:11:22:03", "192.168.8.105", "Xiaomi-15-Ultra", "5G",    3.5f,  0.6f,  268.0,  50.2 },
        { "aa:bb:cc:11:22:04", "192.168.8.112", "Apple-TV-4K",     "有线",  0.42f, 0.08f, 920.0,  25.0 },
        { "aa:bb:cc:11:22:05", "192.168.8.118", "Synology-NAS",    "有线",  0.05f, 0.12f, 1800.0, 248.0 },
        { "aa:bb:cc:11:22:06", "192.168.8.124", "HomePod-mini",    "2.4G",  0.0f,  0.0f,   12.0,   2.6 },
    };
    st->client_count = 6;
    for (int i = 0; i < 6; i++) {
        snprintf(st->clients[i].mac, sizeof(st->clients[i].mac), "%s", dcli[i].mac);
        snprintf(st->clients[i].ip, sizeof(st->clients[i].ip), "%s", dcli[i].ip);
        snprintf(st->clients[i].name, sizeof(st->clients[i].name), "%s", dcli[i].name);
        snprintf(st->clients[i].access, sizeof(st->clients[i].access), "%s", dcli[i].access);
        st->clients[i].rx_bps = dcli[i].rx_mbps * 1000.0f * 1000.0f / 8.0f;
        st->clients[i].tx_bps = dcli[i].tx_mbps * 1000.0f * 1000.0f / 8.0f;
        st->clients[i].today_rx = (uint64_t)(dcli[i].today_rx_mb * 1024.0 * 1024.0);
        st->clients[i].today_tx = (uint64_t)(dcli[i].today_tx_mb * 1024.0 * 1024.0);
        st->clients[i].today_bytes = st->clients[i].today_rx + st->clients[i].today_tx;
    }
    /* Seed realistic 30s live speed-test waveform for primary demo client (MB/s) */
    static const float demo_rx_mb[DETAIL_HIST_LEN] = {
        0.2f, 0.3f, 0.2f, 0.5f, 1.8f, 4.2f, 8.6f, 12.4f, 16.0f, 19.5f,
        22.8f, 25.1f, 26.4f, 24.8f, 27.2f, 28.0f, 26.5f, 27.9f, 29.1f, 28.4f,
        25.6f, 23.2f, 24.9f, 27.5f, 28.8f, 27.1f, 26.0f, 27.8f, 28.9f, 28.4f
    };
    static const float demo_tx_mb[DETAIL_HIST_LEN] = {
        0.1f, 0.1f, 0.1f, 0.2f, 0.4f, 0.8f, 1.4f, 2.0f, 2.5f, 3.1f,
        3.6f, 4.0f, 4.2f, 3.9f, 4.3f, 4.5f, 4.1f, 4.4f, 4.6f, 4.3f,
        3.8f, 3.5f, 3.9f, 4.2f, 4.4f, 4.1f, 3.9f, 4.1f, 4.3f, 4.2f
    };
    snprintf(st->detail_mac, sizeof(st->detail_mac), "%s", st->clients[0].mac);
    st->detail_live_valid = true;
    st->detail_rx_bps = 28.4f * 1024.0f * 1024.0f;
    st->detail_tx_bps = 4.2f * 1024.0f * 1024.0f;
    for (int i = 0; i < DETAIL_HIST_LEN; i++) {
        st->detail_rx_hist[i] = demo_rx_mb[i] * 1024.0f * 1024.0f;
        st->detail_tx_hist[i] = demo_tx_mb[i] * 1024.0f * 1024.0f;
    }

    /* Seed demo 5G & 2.4G Wi-Fi QR codes */
    st->disable_wifi_qr = false;
    update_wifi_qr_slot(&st->wifi_qr[0], "5G", "GL-VB7200BE-7d0-5G", "maofan-demo-2026", false);
    update_wifi_qr_slot(&st->wifi_qr[1], "2.4G", "GL-VB7200BE-7d0", "maofan-demo-2026", false);
}

/* =========================================================================
 * Linux Framebuffer, Backlight & Touchscreen Daemon
 * ========================================================================= */

static volatile sig_atomic_t g_running = 1;

static void on_signal(int sig) {
    (void)sig;
    g_running = 0;
}

static int g_bl_max = 120;
static int g_fb_fd = -1;

static void bl_set(int brightness, bool power_on) {
    char buf[16];
    if (brightness < 20) brightness = 20;
    if (brightness > g_bl_max) brightness = g_bl_max;
    if (power_on) {
#ifdef __linux__
        if (g_fb_fd >= 0) {
            ioctl(g_fb_fd, FBIOBLANK, FB_BLANK_UNBLANK);
        }
#endif
        write_str_file("/sys/class/graphics/fb0/blank", "0\n");
        write_str_file(BL_POWER_PATH, "0\n");
        snprintf(buf, sizeof(buf), "%d\n", brightness);
        write_str_file(BL_BRIGHTNESS_PATH, buf);
    } else {
        write_str_file(BL_POWER_PATH, "4\n");
#ifdef __linux__
        if (g_fb_fd >= 0) {
            ioctl(g_fb_fd, FBIOBLANK, FB_BLANK_POWERDOWN);
        }
#endif
    }
}

static void flush_to_fb(uint16_t *fb_map, int rotate_deg) {
    if (rotate_deg == 180) {
        int n = SCR_W * SCR_H;
        for (int i = 0; i < n; i++) {
            fb_map[i] = g_fb[n - 1 - i];
        }
    } else {
        memcpy(fb_map, g_fb, sizeof(g_fb));
    }
}

static void load_openwrt_tz(void) {
    if (getenv("TZ") && getenv("TZ")[0]) {
        tzset();
        return;
    }
    static const char *paths[] = { "/tmp/TZ", "/etc/TZ" };
    for (size_t i = 0; i < 2; i++) {
        char *buf = read_file_buf(paths[i], 64, NULL);
        if (buf) {
            size_t len = strlen(buf);
            while (len > 0 && isspace((unsigned char)buf[len - 1])) buf[--len] = '\0';
            if (len > 0) {
                setenv("TZ", buf, 1);
                tzset();
                free(buf);
                return;
            }
            free(buf);
        }
    }
    tzset();
}

int main(int argc, char **argv) {
    int brightness = 120;
    int sleep_sec = 0;
    int page = 0;
    int rotate_deg = 0;
    bool flip_touch = false;
    bool allow_wifi_qr = true;
    const char *dump_demo_dir = NULL;
    const char *dump_live_dir = NULL;

    load_openwrt_tz();

    int opt;
    while ((opt = getopt(argc, argv, "b:s:p:q:r:fD:L:h")) != -1) {
        switch (opt) {
            case 'b': brightness = atoi(optarg); break;
            case 's': sleep_sec = atoi(optarg); break;
            case 'p': page = atoi(optarg) % NUM_PAGES; if (page < 0) page = 0; break;
            case 'q': allow_wifi_qr = (atoi(optarg) != 0); break;
            case 'r': rotate_deg = atoi(optarg); break;
            case 'f': flip_touch = true; break;
            case 'D': dump_demo_dir = optarg; break;
            case 'L': dump_live_dir = optarg; break;
            default:
                fprintf(stderr, "Usage: %s [-b brightness] [-s sleep_sec] [-p page] [-q 0|1] [-r 0|180] [-f] [-D demo_dir] [-L live_dir]\n", argv[0]);
                return 1;
        }
    }

    if (dump_demo_dir) {
        mf_state_t demo;
        fill_demo_state(&demo);
        struct tm tm_demo;
        memset(&tm_demo, 0, sizeof(tm_demo));
        tm_demo.tm_mon = 11; /* Dec */
        tm_demo.tm_mday = 26;
        tm_demo.tm_wday = 6; /* Sat */
        tm_demo.tm_hour = 1;
        tm_demo.tm_min = 32;
        char outp[256];
        for (int p = 0; p < NUM_PAGES; p++) {
            render_view(p, SUB_NONE, 0, "", 0, &demo, &tm_demo, 100, false);
            snprintf(outp, sizeof(outp), "%s/page_%d.ppm", dump_demo_dir, p);
            if (!save_ppm(outp)) {
                fprintf(stderr, "Failed to write %s\n", outp);
                return 1;
            }
        }
        render_view(0, SUB_CLIENT_LIST, 0, "", 0, &demo, &tm_demo, 100, false);
        snprintf(outp, sizeof(outp), "%s/sub_clients.ppm", dump_demo_dir);
        if (!save_ppm(outp)) return 1;

        struct tm tm_detail = tm_demo;
        tm_detail.tm_hour = 15;
        tm_detail.tm_min = 20;
        render_view(0, SUB_CLIENT_DETAIL, 0, demo.clients[0].mac, 0, &demo, &tm_detail, 100, false);
        snprintf(outp, sizeof(outp), "%s/sub_detail.ppm", dump_demo_dir);
        if (!save_ppm(outp)) return 1;

        render_view(3, SUB_WIFI_QR, 0, "", 0, &demo, &tm_demo, 100, false);
        snprintf(outp, sizeof(outp), "%s/sub_wifi_qr.ppm", dump_demo_dir);
        if (!save_ppm(outp)) return 1;

        return 0;
    }

    if (dump_live_dir) {
        mf_state_t st;
        memset(&st, 0, sizeof(st));
        st.disable_wifi_qr = !allow_wifi_qr;
        st.cpu_cores = (int)sysconf(_SC_NPROCESSORS_ONLN);
        if (st.cpu_cores < 1) st.cpu_cores = 1;
        st.gw_latency_ms = -1.0f;
        st.cpu_temp = -1;
        st.wifi_temp = -1;
        strcpy(st.nat_type, "unknown");
        strcpy(st.tcp_cc, "CUBIC");
        poll_all(&st, true);
        usleep(400000);
        poll_all(&st, false);
        time_t tnow = time(NULL);
        struct tm tm_now;
        localtime_r(&tnow, &tm_now);
        char outp[256];
        for (int p = 0; p < NUM_PAGES; p++) {
            render_view(p, SUB_NONE, 0, "", 0, &st, &tm_now, 100, false);
            snprintf(outp, sizeof(outp), "%s/live_%d.ppm", dump_live_dir, p);
            if (!save_ppm(outp)) {
                fprintf(stderr, "Failed to write %s\n", outp);
                return 1;
            }
        }
        render_view(0, SUB_CLIENT_LIST, 0, "", 0, &st, &tm_now, 100, false);
        snprintf(outp, sizeof(outp), "%s/live_clients.ppm", dump_live_dir);
        save_ppm(outp);
        render_view(3, SUB_WIFI_QR, 0, "", 0, &st, &tm_now, 100, false);
        snprintf(outp, sizeof(outp), "%s/live_wifi_qr.ppm", dump_live_dir);
        save_ppm(outp);
        return 0;
    }

#ifndef __linux__
    (void)brightness; (void)sleep_sec; (void)page; (void)rotate_deg; (void)flip_touch; (void)allow_wifi_qr;
    (void)on_signal; (void)bl_set; (void)flush_to_fb; (void)g_fb_fd; (void)g_bl_max;
    (void)poll_selected_client_1s;
    fprintf(stderr, "Live framebuffer mode requires Linux. Use -D <dir> on macOS for preview.\n");
    return 1;
#else
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);
    signal(SIGCHLD, SIG_IGN);

    uint64_t bm = 0;
    if (read_u64_file(BL_MAX_PATH, &bm) && bm >= 10 && bm <= 4096) {
        g_bl_max = (int)bm;
    }

    int fb_fd = open("/dev/fb0", O_RDWR);
    if (fb_fd < 0) {
        perror("open /dev/fb0");
        return 1;
    }
    g_fb_fd = fb_fd;
    struct fb_var_screeninfo vinfo;
    struct fb_fix_screeninfo finfo;
    if (ioctl(fb_fd, FBIOGET_VSCREENINFO, &vinfo) != 0 ||
        ioctl(fb_fd, FBIOGET_FSCREENINFO, &finfo) != 0) {
        perror("ioctl fb0");
        close(fb_fd);
        return 1;
    }
    if (vinfo.xres != SCR_W || vinfo.yres != SCR_H || vinfo.bits_per_pixel != 16) {
        fprintf(stderr, "Unsupported fb0 geometry: %ux%u %ubpp\n",
                vinfo.xres, vinfo.yres, vinfo.bits_per_pixel);
        close(fb_fd);
        return 1;
    }

    uint16_t *fb_map = mmap(NULL, finfo.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fb_fd, 0);
    if (fb_map == MAP_FAILED) {
        perror("mmap fb0");
        close(fb_fd);
        return 1;
    }

    int touch_fd = open("/dev/input/event0", O_RDONLY | O_NONBLOCK);
    if (touch_fd < 0) {
        fprintf(stderr, "Warning: cannot open /dev/input/event0 (%s), running display-only\n", strerror(errno));
    } else {
        /* Exclusively grab touchscreen so stray background daemons cannot receive taps */
        ioctl(touch_fd, EVIOCGRAB, 1);
    }

    /* Brightness presets: 100%, 60%, 25% */
    const int br_levels[3] = { g_bl_max, (g_bl_max * 60) / 100, (g_bl_max * 25) / 100 };
    const int br_pcts[3] = { 100, 60, 25 };
    int br_idx = 0;
    if (brightness <= br_levels[2] + 5) br_idx = 2;
    else if (brightness <= br_levels[1] + 10) br_idx = 1;
    brightness = br_levels[br_idx];

    bool screen_on = true;
    bool need_backlight_on = true;

    mf_state_t st;
    memset(&st, 0, sizeof(st));
    st.disable_wifi_qr = !allow_wifi_qr;
    st.cpu_cores = (int)sysconf(_SC_NPROCESSORS_ONLN);
    if (st.cpu_cores < 1) st.cpu_cores = 1;
    st.gw_latency_ms = -1.0f;
    st.cpu_temp = -1;
    st.wifi_temp = -1;
    strcpy(st.nat_type, "unknown");
    strcpy(st.tcp_cc, "CUBIC");

    poll_all(&st, true);

    double last_draw = 0.0;
    double last_touch = mono_now();
    double br_flash_until = 0.0;
    bool need_redraw = true;

    mf_subpage_t subpage = SUB_NONE;
    int client_page = 0;
    char selected_mac[20] = "";
    int qr_band_idx = 0;

    /* Touch tracking
     * GL-VB7200BE CST353X hardware calibration (matches gl_screen lv_evdev_set_calibration):
     *   X: 0..171 (normal left->right)
     *   Y: 319..0 (inverted: raw 319 = top, raw 0 = bottom -> screen_y = 319 - raw_y)
     *   cst353x emits ABS_X, ABS_Y, ABS_MT_TRACKING_ID, BTN_TOUCH(1) in that order.
     */
    bool invert_y = !flip_touch;
    bool touching = false;
    int cur_x = 0, cur_y = 0;
    int start_x = 0, start_y = 0;
    bool seen_abs = false;

    while (g_running) {
        double now = mono_now();

        /* Auto-exit Wi-Fi QR sub-page after 60s of inactivity */
        if (screen_on && subpage == SUB_WIFI_QR && (now - last_touch) >= QR_AUTO_EXIT_SEC) {
            subpage = SUB_NONE;
            need_redraw = true;
        }

        /* Idle auto-sleep (exit Wi-Fi QR before sleeping so wake never shows stale QR) */
        if (sleep_sec > 0 && screen_on && (now - last_touch) >= (double)sleep_sec) {
            if (subpage == SUB_WIFI_QR) subpage = SUB_NONE;
            screen_on = false;
            need_backlight_on = false;
            bl_set(brightness, false);
        }

        /* 1-second data refresh + redraw */
        if (screen_on && (need_redraw || (now - last_draw) >= 1.0)) {
            if ((now - last_draw) >= 0.95) {
                poll_all(&st, false);
                poll_selected_client_1s(&st, subpage == SUB_CLIENT_DETAIL ? selected_mac : NULL);
            } else if (subpage == SUB_CLIENT_DETAIL && strcmp(st.detail_mac, selected_mac) != 0) {
                poll_selected_client_1s(&st, selected_mac);
            } else if (subpage != SUB_CLIENT_DETAIL && st.detail_mac[0]) {
                poll_selected_client_1s(&st, NULL);
            }
            int max_cp = st.client_count > 0 ? (st.client_count - 1) / 4 : 0;
            if (client_page > max_cp) client_page = max_cp;
            if (client_page < 0) client_page = 0;

            time_t tnow = time(NULL);
            struct tm tm_now;
            localtime_r(&tnow, &tm_now);
            render_view(page, subpage, client_page, selected_mac, qr_band_idx,
                        &st, &tm_now, br_pcts[br_idx], now < br_flash_until);
            if (need_backlight_on) {
                /* Unblank controller + flush fresh frame BEFORE turning backlight on (zero flash) */
                if (g_fb_fd >= 0) ioctl(g_fb_fd, FBIOBLANK, FB_BLANK_UNBLANK);
                write_str_file("/sys/class/graphics/fb0/blank", "0\n");
                flush_to_fb(fb_map, rotate_deg);
                usleep(30000);
                bl_set(brightness, true);
                need_backlight_on = false;
            } else {
                flush_to_fb(fb_map, rotate_deg);
            }
            last_draw = now;
            need_redraw = false;
        }

        /* Multiplex touch input with 100ms timeout */
        if (touch_fd >= 0) {
            struct pollfd pfd = { .fd = touch_fd, .events = POLLIN, .revents = 0 };
            int pr = poll(&pfd, 1, 100);
            if (pr > 0 && (pfd.revents & POLLIN)) {
                struct input_event ev;
                while (read(touch_fd, &ev, sizeof(ev)) == (ssize_t)sizeof(ev)) {
                    if (ev.type == EV_ABS) {
                        if (ev.code == ABS_X || ev.code == ABS_MT_POSITION_X) {
                            cur_x = ev.value;
                            if (cur_x < 0) cur_x = 0;
                            if (cur_x >= SCR_W) cur_x = SCR_W - 1;
                            if (!touching) seen_abs = true;
                            else if (!seen_abs) { start_x = cur_x; }
                        } else if (ev.code == ABS_Y || ev.code == ABS_MT_POSITION_Y) {
                            int yv = invert_y ? (SCR_H - 1 - ev.value) : ev.value;
                            if (yv < 0) yv = 0;
                            if (yv >= SCR_H) yv = SCR_H - 1;
                            cur_y = yv;
                            if (!touching) seen_abs = true;
                            else if (!seen_abs) { start_y = cur_y; }
                        }
                    } else if (ev.type == EV_KEY && ev.code == BTN_TOUCH) {
                        if (ev.value == 1) {
                            touching = true;
                            start_x = cur_x;
                            start_y = cur_y;
                        } else if (ev.value == 0 && touching) {
                            touching = false;
                            seen_abs = false;
                            last_touch = mono_now();

                            if (!screen_on) {
                                /* First tap while asleep renders fresh frame before lighting backlight */
                                screen_on = true;
                                need_backlight_on = true;
                                need_redraw = true;
                                continue;
                            }

                            int dx = cur_x - start_x;
                            int dy = cur_y - start_y;
                            if (abs(dx) >= 28 && abs(dx) > abs(dy)) {
                                if (subpage == SUB_NONE) {
                                    if (dx < 0) page = (page + 1) % NUM_PAGES;
                                    else page = (page + NUM_PAGES - 1) % NUM_PAGES;
                                    need_redraw = true;
                                } else if (subpage == SUB_CLIENT_LIST) {
                                    int total_pages = st.client_count > 0 ? (st.client_count + 3) / 4 : 1;
                                    if (dx > 0) {
                                        if (client_page > 0) client_page--;
                                        else subpage = SUB_NONE;
                                        need_redraw = true;
                                    } else if (dx < 0 && client_page + 1 < total_pages) {
                                        client_page++;
                                        need_redraw = true;
                                    }
                                } else if (subpage == SUB_CLIENT_DETAIL) {
                                    if (dx > 0) {
                                        subpage = SUB_CLIENT_LIST;
                                        need_redraw = true;
                                    }
                                } else if (subpage == SUB_WIFI_QR) {
                                    if (dx > 0) {
                                        subpage = SUB_NONE;
                                        need_redraw = true;
                                    } else if (dx < 0 && st.wifi_qr[0].valid && st.wifi_qr[0].qr_ok &&
                                               st.wifi_qr[1].valid && st.wifi_qr[1].qr_ok) {
                                        qr_band_idx = 1 - qr_band_idx;
                                        need_redraw = true;
                                    }
                                }
                            } else if (abs(dx) < 28 && abs(dy) < 32) {
                                /* Tap: use finger-down coordinate (start_x, start_y) to resist lift-off drift */
                                int tx = start_x;
                                int ty = start_y;

                                if (subpage == SUB_CLIENT_LIST) {
                                    int total_pages = st.client_count > 0 ? (st.client_count + 3) / 4 : 1;
                                    if (ty <= 48) {
                                        subpage = SUB_NONE;
                                        need_redraw = true;
                                    } else if (ty >= 264 && total_pages > 1) {
                                        if (tx < 86 && client_page > 0) {
                                            client_page--;
                                            need_redraw = true;
                                        } else if (tx >= 86 && client_page + 1 < total_pages) {
                                            client_page++;
                                            need_redraw = true;
                                        }
                                    } else if (ty >= 49 && ty < 264) {
                                        int row = (ty - 38) / 56;
                                        int idx = client_page * 4 + row;
                                        if (row >= 0 && row < 4 && idx < st.client_count) {
                                            snprintf(selected_mac, sizeof(selected_mac), "%s", st.clients[idx].mac);
                                            subpage = SUB_CLIENT_DETAIL;
                                            need_redraw = true;
                                        }
                                    }
                                } else if (subpage == SUB_CLIENT_DETAIL) {
                                    if (ty <= 48) {
                                        subpage = SUB_CLIENT_LIST;
                                        need_redraw = true;
                                    }
                                } else if (subpage == SUB_WIFI_QR) {
                                    if (ty <= 48) {
                                        subpage = SUB_NONE;
                                        need_redraw = true;
                                    } else if (ty >= 40 && ty <= 78 &&
                                               st.wifi_qr[0].valid && st.wifi_qr[0].qr_ok &&
                                               st.wifi_qr[1].valid && st.wifi_qr[1].qr_ok) {
                                        qr_band_idx = (tx < 86) ? 0 : 1;
                                        need_redraw = true;
                                    }
                                } else if (page == 0) {
                                    if (tx >= 76 && ty >= 262) {
                                        poll_online_clients(&st);
                                        client_page = 0;
                                        subpage = SUB_CLIENT_LIST;
                                        need_redraw = true;
                                    } else if (tx >= 118) {
                                        page = (page + 1) % NUM_PAGES;
                                        need_redraw = true;
                                    } else if (tx <= 54) {
                                        page = (page + NUM_PAGES - 1) % NUM_PAGES;
                                        need_redraw = true;
                                    }
                                } else if (page == 3) {
                                    if (ty <= 48 && !st.disable_wifi_qr) {
                                        /* Entire top bar opens Wi-Fi QR sub-page when allowed */
                                        poll_wifi_qr_config(&st);
                                        qr_band_idx = (st.wifi_qr[0].valid && st.wifi_qr[0].qr_ok) ? 0 : 1;
                                        subpage = SUB_WIFI_QR;
                                        need_redraw = true;
                                    } else if (ty >= 246 && ty <= 312 && tx <= 85) {
                                        /* Brightness cycle */
                                        br_idx = (br_idx + 1) % 3;
                                        brightness = br_levels[br_idx];
                                        bl_set(brightness, true);
                                        br_flash_until = mono_now() + 2.0;
                                        need_redraw = true;
                                    } else if (ty >= 246 && ty <= 312 && tx >= 86) {
                                        /* Sleep screen */
                                        screen_on = false;
                                        need_backlight_on = false;
                                        bl_set(brightness, false);
                                    } else if (tx >= 122 && ty < 240) {
                                        page = (page + 1) % NUM_PAGES;
                                        need_redraw = true;
                                    } else if (tx <= 50 && ty < 240) {
                                        page = (page + NUM_PAGES - 1) % NUM_PAGES;
                                        need_redraw = true;
                                    }
                                } else {
                                    /* Tap left/right edge on info pages also flips page smoothly */
                                    if (tx >= 118) {
                                        page = (page + 1) % NUM_PAGES;
                                        need_redraw = true;
                                    } else if (tx <= 54) {
                                        page = (page + NUM_PAGES - 1) % NUM_PAGES;
                                        need_redraw = true;
                                    }
                                }
                            }
                        }
                    } else if (ev.type == EV_SYN && ev.code == SYN_REPORT) {
                        if (touching && !seen_abs) {
                            seen_abs = true;
                        }
                    }
                }
            }
        } else {
            usleep(100000);
        }
    }

    if (touch_fd >= 0) {
        ioctl(touch_fd, EVIOCGRAB, 0);
        close(touch_fd);
    }
    munmap(fb_map, finfo.smem_len);
    close(fb_fd);
    return 0;
#endif
}

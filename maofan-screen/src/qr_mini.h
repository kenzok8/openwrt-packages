/*
 * qr_mini.h — Zero-dependency ISO/IEC 18004 QR Code encoder (Versions 1..6,
 * ECC Level L, Byte Mode, up to 134 UTF-8 bytes) for maofan-screen.
 *
 * Self-contained single-header implementation (~3 KB compiled, 0 heap allocs).
 */
#ifndef MAOFAN_QR_MINI_H
#define MAOFAN_QR_MINI_H

#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#define QR_MAX_SIZE 41 /* Version 6 = 41x41 */

typedef struct {
    int size;
    uint8_t mod[QR_MAX_SIZE * QR_MAX_SIZE]; /* 1 = dark, 0 = light */
} qr_code_t;

static inline uint8_t qr_gf_mul(uint8_t x, uint8_t y) {
    uint8_t z = 0;
    for (int i = 7; i >= 0; i--) {
        z = (uint8_t)((z << 1) ^ ((z >> 7) * 0x11Du));
        z ^= (uint8_t)(((y >> i) & 1u) * x);
    }
    return z;
}

static void qr_rs_compute(const uint8_t *data, int data_len, int ec_len, uint8_t *out) {
    uint8_t gen[32];
    memset(gen, 0, sizeof(gen));
    gen[ec_len - 1] = 1;
    uint8_t root = 1;
    for (int i = 0; i < ec_len; i++) {
        for (int j = 0; j < ec_len; j++) {
            gen[j] = qr_gf_mul(gen[j], root);
            if (j + 1 < ec_len) gen[j] ^= gen[j + 1];
        }
        root = qr_gf_mul(root, 0x02);
    }

    memset(out, 0, (size_t)ec_len);
    for (int i = 0; i < data_len; i++) {
        uint8_t factor = data[i] ^ out[0];
        memmove(out, out + 1, (size_t)(ec_len - 1));
        out[ec_len - 1] = 0;
        for (int j = 0; j < ec_len; j++) {
            out[j] ^= qr_gf_mul(gen[j], factor);
        }
    }
}

static inline void qr_set_func(uint8_t *mod, uint8_t *is_func, int sz, int x, int y, bool dark) {
    if (x < 0 || y < 0 || x >= sz || y >= sz) return;
    mod[y * sz + x] = dark ? 1u : 0u;
    is_func[y * sz + x] = 1u;
}

static void qr_draw_finder(uint8_t *mod, uint8_t *is_func, int sz, int cx, int cy) {
    for (int dy = -4; dy <= 4; dy++) {
        for (int dx = -4; dx <= 4; dx++) {
            int adx = dx < 0 ? -dx : dx;
            int ady = dy < 0 ? -dy : dy;
            int dist = adx > ady ? adx : ady;
            bool dark = (dist != 2 && dist != 4);
            qr_set_func(mod, is_func, sz, cx + dx, cy + dy, dark);
        }
    }
}

static void qr_draw_align(uint8_t *mod, uint8_t *is_func, int sz, int cx, int cy) {
    for (int dy = -2; dy <= 2; dy++) {
        for (int dx = -2; dx <= 2; dx++) {
            int adx = dx < 0 ? -dx : dx;
            int ady = dy < 0 ? -dy : dy;
            int dist = adx > ady ? adx : ady;
            qr_set_func(mod, is_func, sz, cx + dx, cy + dy, dist != 1);
        }
    }
}

static void qr_draw_format(uint8_t *mod, uint8_t *is_func, int sz, int mask) {
    /* ECC Level L = 01 (bits 4..3), mask (bits 2..0) -> 5-bit data */
    int data = (1 << 3) | (mask & 7);
    int rem = data;
    for (int i = 0; i < 10; i++) {
        rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    int bits = ((data << 10) | rem) ^ 0x5412;

    for (int i = 0; i <= 5; i++) qr_set_func(mod, is_func, sz, 8, i, ((bits >> i) & 1) != 0);
    qr_set_func(mod, is_func, sz, 8, 7, ((bits >> 6) & 1) != 0);
    qr_set_func(mod, is_func, sz, 8, 8, ((bits >> 7) & 1) != 0);
    qr_set_func(mod, is_func, sz, 7, 8, ((bits >> 8) & 1) != 0);
    for (int i = 9; i < 15; i++) qr_set_func(mod, is_func, sz, 14 - i, 8, ((bits >> i) & 1) != 0);

    for (int i = 0; i < 8; i++) qr_set_func(mod, is_func, sz, sz - 1 - i, 8, ((bits >> i) & 1) != 0);
    for (int i = 8; i < 15; i++) qr_set_func(mod, is_func, sz, 8, sz - 15 + i, ((bits >> i) & 1) != 0);
    qr_set_func(mod, is_func, sz, 8, sz - 8, true); /* Dark module */
}

static bool qr_mask_bit(int mask, int x, int y) {
    switch (mask) {
        case 0: return ((x + y) % 2) == 0;
        case 1: return (y % 2) == 0;
        case 2: return (x % 3) == 0;
        case 3: return ((x + y) % 3) == 0;
        case 4: return ((y / 2 + x / 3) % 2) == 0;
        case 5: return ((x * y) % 2 + (x * y) % 3) == 0;
        case 6: return (((x * y) % 2 + (x * y) % 3) % 2) == 0;
        default: return (((x + y) % 2 + (x * y) % 3) % 2) == 0;
    }
}

static int qr_penalty(const uint8_t *mod, int sz) {
    int score = 0;
    /* Rule 1: adjacent modules in row/col */
    for (int y = 0; y < sz; y++) {
        int run = 1;
        for (int x = 1; x < sz; x++) {
            if (mod[y * sz + x] == mod[y * sz + x - 1]) {
                run++;
                if (run == 5) score += 3;
                else if (run > 5) score += 1;
            } else run = 1;
        }
    }
    for (int x = 0; x < sz; x++) {
        int run = 1;
        for (int y = 1; y < sz; y++) {
            if (mod[y * sz + x] == mod[(y - 1) * sz + x]) {
                run++;
                if (run == 5) score += 3;
                else if (run > 5) score += 1;
            } else run = 1;
        }
    }
    /* Rule 2: 2x2 blocks */
    for (int y = 0; y < sz - 1; y++) {
        for (int x = 0; x < sz - 1; x++) {
            uint8_t c = mod[y * sz + x];
            if (c == mod[y * sz + x + 1] && c == mod[(y + 1) * sz + x] && c == mod[(y + 1) * sz + x + 1]) {
                score += 3;
            }
        }
    }
    /* Rule 4: dark balance */
    int dark = 0;
    for (int i = 0; i < sz * sz; i++) dark += mod[i];
    int diff = dark * 20 - sz * sz * 10;
    if (diff < 0) diff = -diff;
    score += (diff / (sz * sz)) * 10;
    return score;
}

/* Encode arbitrary UTF-8 string (<= 134 bytes) into QR Version 1..6 ECC-L */
static bool qr_encode_text(const char *text, qr_code_t *out) {
    static const struct {
        int ver, data_bytes, ec_per_block, blocks, align_pos;
    } VTAB[6] = {
        { 1,  19,  7, 1,  0 },
        { 2,  34, 10, 1, 18 },
        { 3,  55, 15, 1, 22 },
        { 4,  80, 20, 1, 26 },
        { 5, 108, 26, 1, 30 },
        { 6, 136, 18, 2, 34 },
    };

    size_t len = strlen(text);
    /* Byte mode overhead: 4-bit mode + 8-bit length = 12 bits (+4 terminator <= 2 bytes) */
    int vi = -1;
    for (int i = 0; i < 6; i++) {
        if ((int)len + 2 <= VTAB[i].data_bytes) {
            vi = i;
            break;
        }
    }
    if (vi < 0) return false;

    int ver = VTAB[vi].ver;
    int data_cap = VTAB[vi].data_bytes;
    int ec_len = VTAB[vi].ec_per_block;
    int blocks = VTAB[vi].blocks;
    int sz = ver * 4 + 17;

    /* 1. Build byte-mode data stream */
    uint8_t data[140];
    memset(data, 0, sizeof(data));
    int bit_pos = 0;
    /* Helper inline bit packing */
    #define QR_PUT_BITS(val, nbits) do { \
        for (int _k = (nbits) - 1; _k >= 0; _k--) { \
            if (((val) >> _k) & 1) data[bit_pos >> 3] |= (uint8_t)(1u << (7 - (bit_pos & 7))); \
            bit_pos++; \
        } \
    } while (0)

    QR_PUT_BITS(0x4, 4); /* Byte mode */
    QR_PUT_BITS((int)len, 8);
    for (size_t i = 0; i < len; i++) {
        QR_PUT_BITS((unsigned char)text[i], 8);
    }
    int max_bits = data_cap * 8;
    int term = max_bits - bit_pos;
    if (term > 4) term = 4;
    if (term > 0) QR_PUT_BITS(0, term);
    while (bit_pos & 7) bit_pos++;
    int byte_pos = bit_pos >> 3;
    uint8_t pad_bytes[2] = { 0xEC, 0x11 };
    for (int p = 0; byte_pos < data_cap; p++) {
        data[byte_pos++] = pad_bytes[p & 1];
    }
    #undef QR_PUT_BITS

    /* 2. Compute RS ECC blocks and interleave into final codewords */
    uint8_t codewords[180];
    int cw_len = 0;
    int blk_data = data_cap / blocks;
    uint8_t ecc[2][32];
    for (int b = 0; b < blocks; b++) {
        qr_rs_compute(data + b * blk_data, blk_data, ec_len, ecc[b]);
    }
    for (int i = 0; i < blk_data; i++) {
        for (int b = 0; b < blocks; b++) {
            codewords[cw_len++] = data[b * blk_data + i];
        }
    }
    for (int i = 0; i < ec_len; i++) {
        for (int b = 0; b < blocks; b++) {
            codewords[cw_len++] = ecc[b][i];
        }
    }

    /* 3. Place function patterns */
    uint8_t base_mod[QR_MAX_SIZE * QR_MAX_SIZE];
    uint8_t is_func[QR_MAX_SIZE * QR_MAX_SIZE];
    memset(base_mod, 0, sizeof(base_mod));
    memset(is_func, 0, sizeof(is_func));

    for (int i = 0; i < sz; i++) {
        qr_set_func(base_mod, is_func, sz, 6, i, (i & 1) == 0);
        qr_set_func(base_mod, is_func, sz, i, 6, (i & 1) == 0);
    }
    qr_draw_finder(base_mod, is_func, sz, 3, 3);
    qr_draw_finder(base_mod, is_func, sz, sz - 4, 3);
    qr_draw_finder(base_mod, is_func, sz, 3, sz - 4);
    if (VTAB[vi].align_pos > 0) {
        qr_draw_align(base_mod, is_func, sz, VTAB[vi].align_pos, VTAB[vi].align_pos);
    }
    /* Reserve format areas */
    qr_draw_format(base_mod, is_func, sz, 0);

    /* 4. Zigzag data placement */
    int bit_idx = 0;
    int total_bits = cw_len * 8;
    for (int right = sz - 1; right >= 1; right -= 2) {
        if (right == 6) right = 5;
        for (int vert = 0; vert < sz; vert++) {
            for (int j = 0; j < 2; j++) {
                int x = right - j;
                bool upward = (((right + 1) & 2) == 0);
                int y = upward ? (sz - 1 - vert) : vert;
                if (!is_func[y * sz + x] && bit_idx < total_bits) {
                    bool dark = ((codewords[bit_idx >> 3] >> (7 - (bit_idx & 7))) & 1) != 0;
                    base_mod[y * sz + x] = dark ? 1u : 0u;
                    bit_idx++;
                }
            }
        }
    }

    /* 5. Pick optimal mask pattern (0..7) */
    int best_mask = 0;
    int best_pen = 1 << 30;
    uint8_t trial[QR_MAX_SIZE * QR_MAX_SIZE];
    uint8_t dummy_func[QR_MAX_SIZE * QR_MAX_SIZE];
    for (int m = 0; m < 8; m++) {
        memcpy(trial, base_mod, (size_t)(sz * sz));
        for (int y = 0; y < sz; y++) {
            for (int x = 0; x < sz; x++) {
                if (!is_func[y * sz + x] && qr_mask_bit(m, x, y)) {
                    trial[y * sz + x] ^= 1u;
                }
            }
        }
        qr_draw_format(trial, dummy_func, sz, m);
        int pen = qr_penalty(trial, sz);
        if (pen < best_pen) {
            best_pen = pen;
            best_mask = m;
            memcpy(out->mod, trial, (size_t)(sz * sz));
        }
    }
    (void)best_mask;
    out->size = sz;
    return true;
}

#endif

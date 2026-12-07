/* Integer port of the Rev3 MatteStream baseline. Scratch arrays reside in PS
 * DDR. Process one owned frame at a time; controls advance at frame boundaries. */
#include "baseline.h"
#include "../config.h"
#include "baseline_coefficients.h"
#include <stdlib.h>
#include <string.h>

#define W VIDEO1_COLUMNS
#define H VIDEO1_ROWS
#define NX ((W + 7) / 8)
#define NY ((H + 7) / 8)
#define AX ((W + 2) / 4 + 1)
#define AY ((H + 2) / 4 + 1)
_Static_assert(W % 8 == 0 && H % 8 == 0, "Rev3 board mode requires whole 8x8 tiles");

typedef struct {
    int r, g, b;
} Color;
typedef struct {
    int y, rg, gb;
} Guide;
typedef struct {
    unsigned char c[3];
} Pixel;
static uint32_t integral[H + 33][W + 33][4];
static int16_t coarse[NY][NX][15];
static Guide guide[H][W], surface[H][W];
static Pixel anchors[AY][AX], mapped[H][W];
static uint16_t horizontal[H][W][3];
static void (*poll_io)(void);
static void yield_row(int y) {
    if (poll_io && y % 8 == 0)
        poll_io();
}
static int control[5] = {192, 112, 90, 256, 256}, frames_seen;
static int lo(int a, int b) {
    return a < b ? a : b;
}
static int hi(int a, int b) {
    return a > b ? a : b;
}
static int clip(int n, int a, int b) {
    return lo(b, hi(n, a));
}
static int floor_div(int n, int d) {
    return n >= 0 ? n / d : -((-n + d - 1) / d);
}
static Color camera(uint32_t p) { /* PG286: demosaic word is R:B:G from MSB to LSB. */
    return (Color){(p >> 20) & 1023, p & 1023, (p >> 10) & 1023};
}
static int luma(Color p) {
    return (77 * p.r + 150 * p.g + 29 * p.b + 128) >> 8;
}
static Guide axes(Color c) {
    return (Guide){luma(c), c.r - c.g, c.g - c.b};
}
static void put_axes(int *f, Guide g) {
    f[0] = g.y;
    f[1] = g.rg;
    f[2] = g.gb;
}

static void make_integral(const uint32_t *raw) {
    for (int y = 0; y < H + 32; y++) {
        yield_row(y);
        int yy = clip(y - 16, 0, H - 1);
        unsigned sum[4] = {0};
        for (int x = 0; x < W + 32; x++) {
            int xx = clip(x - 16, 0, W - 1);
            Color c = camera(raw[yy * W + xx]);
            int v = luma(c);
            int dx = abs(v - luma(camera(raw[yy * W + hi(0, xx - 1)])));
            int dy = abs(v - luma(camera(raw[hi(0, yy - 1) * W + xx])));
            int f[] = {c.r, c.g, c.b, (dx + dy + 1) >> 1};
            for (int k = 0; k < 4; k++) {
                sum[k] += f[k];
                integral[y + 1][x + 1][k] = integral[y][x + 1][k] + sum[k];
            }
        }
    }
}
static int box(int x, int y, int r, int c) {
    int a = x + 16 - r, b = y + 16 - r, d = 2 * r + 1;
    uint32_t s = integral[b + d][a + d][c] - integral[b][a + d][c] - integral[b + d][a][c] +
                 integral[b][a][c];
    return (s + d * d / 2) / (d * d);
}
static Color mix(Color a, Color b, int lower, int shift) {
    int n = 1 << shift,
        w = clip(hi(abs(a.r - b.r), hi(abs(a.g - b.g), abs(a.b - b.b))) - lower, 0, n);
    return (Color){((n - w) * b.r + w * a.r + n / 2) >> shift,
                   ((n - w) * b.g + w * a.g + n / 2) >> shift,
                   ((n - w) * b.b + w * a.b + n / 2) >> shift};
}
static void make_coarse(const uint32_t *raw) {
    static int tiles[NY][NX][5], prefix[NY + 33][NX + 33];
    for (int y = 0; y < NY; y++)
        for (int x = 0; x < NX; x++) {
            Color s = {0};
            for (int j = 0; j < 8; j++)
                for (int i = 0; i < 8; i++) {
                    Color c = camera(raw[(8 * y + j) * W + 8 * x + i]);
                    s.r += c.r;
                    s.g += c.g;
                    s.b += c.b;
                }
            s = (Color){(s.r + 32) >> 6, (s.g + 32) >> 6, (s.b + 32) >> 6};
            Guide g = axes(s);
            int *p = tiles[y][x];
            put_axes(p, g);
            p[3] = 256 * (g.rg > 40 && g.gb > 8 && g.rg < 4 * g.gb + 72 && 2 * g.rg > g.gb);
            p[4] = 256 * (hi(s.r, hi(s.g, s.b)) - lo(s.r, lo(s.g, s.b)) < 72);
        }
    for (int k = 0; k < 5; k++) {
        for (int y = 0; y < NY + 32; y++) {
            int sum = 0;
            for (int x = 0; x < NX + 32; x++) {
                sum += tiles[hi(y - 32, 0)][clip(x - 16, 0, NX - 1)][k];
                prefix[y + 1][x + 1] = prefix[y][x + 1] + sum;
            }
        }
        for (int level = 0; level < 3; level++) {
            int r = 4 << level, d = 2 * r + 1;
            for (int y = 0; y < NY; y++)
                for (int x = 0; x < NX; x++) {
                    int a = x + 16 - r, b = y + 32 - 2 * r;
                    int sum =
                        prefix[b + d][a + d] - prefix[b][a + d] - prefix[b + d][a] + prefix[b][a];
                    coarse[y][x][5 * level + k] = floor_div(sum + d * d / 2, d * d);
                }
        }
    }
}
static void context(int x, int y, int *out) {
    int i = (y - 3) >> 3, j = (x - 3) >> 3, fy = (y - 3) & 7, fx = (x - 3) & 7;
    for (int k = 0; k < 15; k++) {
        int sum = 0;
        for (int b = 0; b < 2; b++)
            for (int a = 0; a < 2; a++)
                sum += (b ? fy : 8 - fy) * (a ? fx : 8 - fx) *
                       coarse[clip(i + b, 0, NY - 1)][clip(j + a, 0, NX - 1)][k];
        out[k] = (sum + 32) >> 6;
    }
}
static void layer(const int *in, int inputs, const int16_t *weights, const int32_t *bias, int n,
                  int shift, int low, int high, int *out) {
    memcpy(out, bias, n * sizeof(*out));
    for (int i = 0; i < inputs; i++)
        for (int j = 0; j < n; j++)
            out[j] += in[i] * weights[i * n + j];
    for (int j = 0; j < n; j++)
        out[j] = clip((out[j] + (1 << (shift - 1))) >> shift, low, high);
}
static Pixel infer(int *f) {
    int tmp[100], hidden[92], scores[41];
    for (int k = 0; k < 9; k++)
        f[k] -= f[9 + k % 3];
    for (int k = 0; k < 44; k++)
        f[k] = clip(((f[k] - center[k]) * gain[k] + 64) >> 7, -1024, 1024);
    layer(f, 44, &w0[0][0], b0, 100, SHIFT0, 0, 1536, tmp);
    layer(tmp, 100, &w1[0][0], b1, 92, SHIFT1, 0, 1536, hidden);
    layer(hidden, 92, &w2[0][0], b2, 41, SHIFT2, -4096, 4095, scores);
    int best = 0, other;
    for (int k = 1; k < 38; k++)
        if (scores[k] > scores[best])
            best = k;
    other = best == 0 ? 1 : 0;
    for (int k = 0; k < 38; k++)
        if (k != best && scores[k] > scores[other])
            other = k;
    int blend = clip(8 - 2 * (scores[best] - scores[other]), 0, 8);
    Pixel p;
    for (int k = 0; k < 3; k++) {
        int v = ((16 - blend) * palette[best][k] + blend * palette[other][k] + 8) >> 4;
        p.c[k] = (7 * v + clip(scores[38 + k] + 128, 0, 255) + 4) >> 3;
    }
    return p;
}
static void features(const uint32_t *raw) {
    int gains[3];
    const int targets[] = {192, 112, 90};
    for (int k = 0; k < 3; k++)
        gains[k] = (targets[k] * 256 + control[k] / 2) / control[k];
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            if (x == 0)
                yield_row(y);
            Color c = camera(raw[y * W + x]);
            Color means[3];
            const int radii[] = {2, 6, 16};
            for (int k = 0; k < 3; k++) {
                int r = radii[k];
                means[k] = (Color){box(x, y, r, 0), box(x, y, r, 1), box(x, y, r, 2)};
            }
            Color fine = mix(c, means[0], 14, 6),
                  s = mix(mix(fine, means[1], 24, 7), means[2], 32, 7);
            guide[y][x] = axes(fine);
            surface[y][x] = axes(s);
            if ((x % 4 && x != W - 1) || (y % 4 && y != H - 1))
                continue;
            int f[44];
            put_axes(f, guide[y][x]);
            put_axes(f + 3, axes(means[1]));
            put_axes(f + 6, axes(means[2]));
            put_axes(f + 9, surface[y][x]);
            f[12] = luma(c) - f[0];
            f[13] = f[0] - f[3];
            f[14] = f[3] - f[6];
            for (int k = 0; k < 3; k++)
                f[15 + k] = box(x, y, radii[k], 3);
            s.r = lo(1023, (s.r * control[3] + 128) >> 8);
            s.b = lo(1023, (s.b * control[4] + 128) >> 8);
            f[18] = (luma(s) * gains[0] + 128) >> 8;
            f[19] = s.r - s.g;
            f[20] = s.g - s.b;
            f[21] = (f[9] * gains[1] + 128) >> 8;
            f[22] = (f[9] * gains[2] + 128) >> 8;
            context(x, y, f + 23);
            f[38] = floor_div(f[10] * 300, hi(64, f[9] + 48));
            f[39] = floor_div(f[11] * 300, hi(64, f[9] + 48));
            f[40] = f[17] - f[15];
            f[41] = f[16] - f[15];
            f[42] = f[0] - f[6];
            f[43] = f[18] - f[9];
            anchors[(y + 3) / 4][(x + 3) / 4] = infer(f);
        }
}
static Pixel hue(Guide g, Pixel p) {
    int green = g.y - ((77 * g.rg - 29 * g.gb + 128) >> 8);
    int s[] = {clip((green + g.rg + 2) >> 2, 0, 255), clip((green + 2) >> 2, 0, 255),
               clip((green - g.gb + 2) >> 2, 0, 255)};
    int mx = hi(s[0], hi(s[1], s[2])), mn = lo(s[0], lo(s[1], s[2])), span = mx - mn;
    int pm = lo(p.c[0], lo(p.c[1], p.c[2])), ps = hi(p.c[0], hi(p.c[1], p.c[2])) - pm;
    int diff = 0;
    for (int k = 0; k < 3; k++) {
        int a = ((s[k] - mn) * 64 + span / 2) / hi(1, span),
            b = ((p.c[k] - pm) * 64 + ps / 2) / hi(1, ps);
        diff = hi(diff, abs(a - b));
    }
    int vivid = clip((5 * span - 2 * mx - 8) >> 1, 0, 32), dir = hi(vivid, clip(ps - 12, 0, 32));
    int severity =
        hi(lo(clip((diff - 20) * 2, 0, 32), dir), lo(clip(span - 2 * ps - 8, 0, 32), vivid));
    int w = (clip(lo(span - 38, 4 * span - mx), 0, 32) * severity + 16) >> 5;
    for (int k = 0; k < 3; k++) {
        int m = 32 + ((s[k] * 196 + 128) >> 8);
        m = (m & ~7) + clip(((m & 7) - 2) * 2, 0, 8);
        p.c[k] = (p.c[k] * (32 - w) + m * w + 16) >> 5;
    }
    int br = s[2] - s[0], bg = s[2] - s[1], gr = s[1] - s[0], gb = -bg;
    int blue = clip(lo(2 * (br - 14), 4 * (bg - 3)), 0, 32),
        greenw = clip(lo(3 * (gr - 12), 3 * (gb - 8)), 0, 32);
    int be = hi((br >> 1) - (p.c[2] - p.c[0]), (bg >> 1) - (p.c[2] - p.c[1]));
    int ge = hi((gr >> 1) - (p.c[1] - p.c[0]), (gb >> 1) - (p.c[1] - p.c[2]));
    w = hi(lo(blue, clip(4 * be, 0, 32)), lo(greenw, clip(4 * ge, 0, 32)));
    int sy = luma((Color){s[0], s[1], s[2]}), my = luma((Color){p.c[0], p.c[1], p.c[2]});
    for (int k = 0; k < 3; k++) {
        int tint = clip(my + ((3 * (s[k] - sy) + 2) >> 2), 0, 255);
        p.c[k] = ((32 - w) * p.c[k] + w * tint + 16) >> 5;
    }
    return p;
}
static void reconstruct(void) {
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            if (x == 0)
                yield_row(y);
            int x0 = x & ~3, y0 = y & ~3, x1 = lo(W - 1, x0 + 4), y1 = lo(H - 1, y0 + 4);
            int sum[3] = {0}, norm = 0;
            for (int j = 0; j < 2; j++)
                for (int i = 0; i < 2; i++) {
                    int xx = i ? x1 : x0, yy = j ? y1 : y0;
                    int w = (i ? x - x0 : x1 - x) * (j ? y - y0 : y1 - y);
                    Guide a = guide[y][x], b = guide[yy][xx];
                    int d = lo(
                        63, (abs(a.y - b.y) + ((abs(a.rg - b.rg) + abs(a.gb - b.gb)) >> 1)) >> 3);
                    w *= hi(1, 32768 / (128 + 3 * d * d));
                    norm += w;
                    Pixel p = anchors[(yy + 3) / 4][(xx + 3) / 4];
                    for (int k = 0; k < 3; k++)
                        sum[k] += w * p.c[k];
                }
            Pixel p;
            for (int k = 0; k < 3; k++)
                p.c[k] = (sum[k] + norm / 2) / norm;
            mapped[y][x] = hue(surface[y][x], p);
        }
}
static void finish(const uint32_t *raw, uint64_t *pairs) {
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            for (int k = 0; k < 3; k++) {
                int sum = 0;
                for (int i = -3; i <= 3; i++)
                    sum += (4 - abs(i)) * mapped[y][clip(x + i, 0, W - 1)].c[k];
                horizontal[y][x][k] = sum;
            }
    static const int dx[] = {1, 0, 1, 1}, dy[] = {0, 1, 1, -1};
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            if (x == 0)
                yield_row(y);
            Pixel p = mapped[y][x];
            int isolation = 32;
            for (int j = 0; j < 4; j++) {
                Pixel a = mapped[clip(y - dy[j], 0, H - 1)][clip(x - dx[j], 0, W - 1)];
                Pixel b = mapped[clip(y + dy[j], 0, H - 1)][clip(x + dx[j], 0, W - 1)];
                int e = 0;
                for (int k = 0; k < 3; k++)
                    e = hi(e, hi(abs(a.c[k] - p.c[k]), abs(b.c[k] - p.c[k])));
                isolation = lo(isolation, e);
            }
            unsigned rgb = 0;
            for (int k = 0; k < 3; k++) {
                int sum = 128;
                for (int j = -3; j <= 3; j++)
                    sum += (4 - abs(j)) * horizontal[clip(y + j, 0, H - 1)][x][k];
                rgb = (rgb << 8) |
                      (p.c[k] + clip((sum >> 8) - p.c[k], -2 - isolation, 2 + isolation));
            }
            Color src = camera(raw[y * W + x]);
            uint32_t rgb10 = (src.r << 20) | (src.g << 10) | src.b;
            pairs[y * W + x] = ((uint64_t)rgb << 32) | rgb10;
        }
}
static int percentile(const int *hist, int count, int percent) {
    int rank = (percent * count + 99) / 100, sum = 0;
    for (int k = 0; k < 64; k++) {
        sum += hist[k];
        if (sum >= rank)
            return 4 * k + 2;
    }
    return 254;
}
static void update_controls(const uint32_t *raw) {
    int hist[3][64] = {{0}}, counts[3] = {0}, gray = 0;
    int64_t sums[3] = {0};
    for (int y = 0; y < H; y += 4)
        for (int x = 0; x < W; x += 4) {
            Color c = camera(raw[y * W + x]);
            c.r >>= 2;
            c.g >>= 2;
            c.b >>= 2;
            int v = luma(c), rg = c.r - c.g, gb = c.g - c.b, rb = c.r - c.b;
            ++hist[0][v / 4];
            ++counts[0];
            if (rg > 8 && gb >= 2 && rg < 4 * gb + 18 && 5 * rg > 2 * gb && 4 * rb > v &&
                10 * rb < 11 * v && v > 33) {
                ++hist[1][v / 4];
                ++counts[1];
            }
            if (gb >= 6 && rg >= -(gb >> 1) && 2 * rg <= gb + 4 && 6 * gb > v && 2 * gb < v &&
                v >= 27 && v < 192) {
                ++hist[2][v / 4];
                ++counts[2];
            }
            if (v >= 96 && v < 240 && 6 * (hi(c.r, hi(c.g, c.b)) - lo(c.r, lo(c.g, c.b))) <= v) {
                gray++;
                sums[0] += c.r;
                sums[1] += c.g;
                sums[2] += c.b;
            }
        }
    int floor = hi(4, (counts[0] + 127) / 128);
    int target[] = {clip(percentile(hist[0], counts[0], 94), 120, 236), 112, 90, 256, 256};
    if (counts[1] >= floor)
        target[1] = clip(percentile(hist[1], counts[1], 70), 52, 190);
    if (counts[2] >= floor)
        target[2] = clip(percentile(hist[2], counts[2], 50), 42, 170);
    if (gray >= floor) {
        target[3] = clip((256 * sums[1] + sums[0] / 2) / sums[0], 236, 278);
        target[4] = clip((256 * sums[1] + sums[2] / 2) / sums[2], 236, 278);
    }
    for (int k = 0; k < 5; k++) {
        int d = target[k] - control[k];
        if (!frames_seen)
            control[k] = target[k];
        else if (abs(d) > 2)
            control[k] += (d > 0 ? 1 : -1) * ((abs(d) + 1) / 2);
    }
    frames_seen = 1;
}
void rev3_make_pairs(const uint32_t *raw, uint64_t *pairs, void (*service)(void)) {
    poll_io = service;
    make_integral(raw);
    make_coarse(raw);
    features(raw);
    reconstruct();
    finish(raw, pairs);
    update_controls(raw);
}

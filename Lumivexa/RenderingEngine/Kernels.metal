#include <CoreImage/CoreImage.h>
using namespace metal;

static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

extern "C" { namespace coreimage {

// How much a pixel looks like skin, from chroma alone so it holds for light and dark skin.
float4 skinLikelihood(sample_t s, sample_t region) {
    float3 c = s.a > 0.0 ? s.rgb / s.a : s.rgb;
    c = clamp(c, 0.0, 1.0);
    float y = luma(c) + 0.02;
    float rg = (c.r - c.g) / y, rb = (c.r - c.b) / y;
    float m = smoothstep(-0.02, 0.10, rg) * smoothstep(0.02, 0.18, rb) * (1.0 - smoothstep(1.5, 2.4, rg));
    float v = m * region.r;
    return float4(v, v, v, 1.0);
}

// Edge-preserving blur: 24 taps on two rings weighted by colour similarity.
float4 bilateral(sampler src, float radius, float sigma, destination dest) {
    float2 p = dest.coord();
    float4 c = src.sample(src.transform(p));
    float3 sum = c.rgb; float total = 1.0;
    float k = -1.0 / (2.0 * sigma * sigma);
    for (int i = 0; i < 24; i++) {
        float a = float(i) * 2.399963;
        float r = radius * sqrt((float(i) + 0.5) / 24.0);
        float3 q = src.sample(src.transform(p + r * float2(cos(a), sin(a)))).rgb;
        float3 d = q - c.rgb;
        float w = exp(dot(d, d) * k);
        sum += q * w; total += w;
    }
    return float4(sum / total, c.a);
}

// Blend towards the smoothed picture but hand back part of the fine detail, so pores survive.
float4 smoothSkin(sample_t s, sample_t soft, sample_t fine, sample_t mask, float amount, float texture) {
    float3 detail = s.rgb - fine.rgb;
    float3 target = soft.rgb + detail * texture;
    return float4(mix(s.rgb, target, clamp(mask.r * amount, 0.0, 1.0)), s.a);
}

// Pull only small dark or reddish spots up to their surroundings.
float4 evenSpots(sample_t s, sample_t around, sample_t mask, float dark, float red) {
    float d = luma(around.rgb) - luma(s.rgb);
    float r = (s.r - s.g) - (around.r - around.g);
    float w = clamp(smoothstep(0.012, 0.06, d) * dark + smoothstep(0.015, 0.07, r) * red, 0.0, 1.0) * mask.r;
    return float4(mix(s.rgb, around.rgb, w), s.a);
}

float4 reduceShine(sample_t s, sample_t around, sample_t mask, float amount) {
    float d = luma(s.rgb) - luma(around.rgb);
    float w = smoothstep(0.03, 0.18, d) * mask.r * amount;
    return float4(mix(s.rgb, around.rgb, w), s.a);
}

float4 whiten(sample_t s, sample_t mask, float amount, float lift) {
    float y = luma(s.rgb);
    float w = mask.r * amount;
    float3 c = mix(s.rgb, float3(y), w * 0.75);
    c = c + (float3(1.0) * s.a - c) * w * lift;
    return float4(c, s.a);
}

// Pigment that keeps the light and shade underneath.
// mode 0: tint (lips, blush, iris)  1: darken (liner, contour)  2: lighten (highlight, gloss)
float4 pigment(sample_t s, sample_t mask, float4 colour, float amount, float mode) {
    float w = clamp(mask.r * amount, 0.0, 1.0) * s.a;
    float y = luma(s.rgb), cy = max(luma(colour.rgb), 0.02);
    float3 r;
    if (mode < 0.5) {
        float target = mix(y, cy, 0.45);
        r = colour.rgb * (target / cy);
        r += max(y - 0.62, 0.0) * 0.8;
    } else if (mode < 1.5) {
        r = s.rgb * mix(float3(1.0), colour.rgb, 0.92);
    } else {
        r = 1.0 - (1.0 - s.rgb) * (1.0 - colour.rgb * (0.25 + 0.75 * y));
    }
    return float4(mix(s.rgb, clamp(r, 0.0, 1.0), w), s.a);
}

// Four-sector Kuwahara: flat strokes with crisp edges, like gouache.
float4 paint(sampler src, float radius, destination dest) {
    float2 p = dest.coord();
    float best = 1e9; float3 out = float3(0.0);
    float a0 = src.sample(src.transform(p)).a;
    for (int q = 0; q < 4; q++) {
        float2 dir = float2(q % 2 == 0 ? 1.0 : -1.0, q < 2 ? 1.0 : -1.0);
        float3 m = float3(0.0), m2 = float3(0.0);
        for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) {
            float3 c = src.sample(src.transform(p + dir * float2(i, j) * radius / 3.0)).rgb;
            m += c; m2 += c * c;
        }
        m /= 16.0; m2 = abs(m2 / 16.0 - m * m);
        float v = m2.r + m2.g + m2.b;
        if (v < best) { best = v; out = m; }
    }
    return float4(out, a0);
}

// Rows slide sideways in bursts.
float4 glitch(sampler src, float amount, float seed, float band, destination dest) {
    float2 p = dest.coord();
    float row = floor(p.y / band);
    float n = fract(sin(row * 12.9898 + seed * 78.233) * 43758.5453);
    float n2 = fract(sin(row * 39.346 + seed * 11.135) * 24634.6345);
    float shift = n > 0.72 ? (n2 - 0.5) * amount * 6.0 : 0.0;
    float2 q = p + float2(shift, 0.0);
    float4 c = src.sample(src.transform(q));
    float r = src.sample(src.transform(q + float2(amount, 0.0))).r;
    float b = src.sample(src.transform(q - float2(amount, 0.0))).b;
    return float4(r, c.g, b, c.a);
}

float4 scanlines(sample_t s, float spacing, float strength, destination dest) {
    float l = 0.5 + 0.5 * sin(dest.coord().y * 6.28318 / spacing);
    return float4(s.rgb * (1.0 - strength * l), s.a);
}

// Warps return where to read from.
float2 magnify(float2 centre, float radius, float amount, destination dest) {
    float2 p = dest.coord(), d = p - centre;
    float t = length(d) / radius;
    if (t >= 1.0) return p;
    float f = 1.0 - t * t;
    return centre + d * (1.0 - amount * f * f);
}

float2 push(float2 centre, float radius, float2 shift, destination dest) {
    float2 p = dest.coord(), d = p - centre;
    float t = dot(d, d) / (radius * radius);
    if (t >= 1.0) return p;
    float f = 1.0 - t;
    return p - shift * f * f;
}

}}

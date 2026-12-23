// Metal render passes for MelismaKit lyrics.
//
// The renderer owns a linear extended-sRGB render target. All colors arriving
// here are already linear; the CPU converts from the palette's sRGB / Display
// P3 space before building instances.
//
// Blending model:
//   * straight-alpha pipelines write straight color + coverage and rely on
//     classic source-over blending, which leaves the target premultiplied;
//   * premultiplied pipelines are used when drawing into intermediate or
//     additive textures.
//
// Function constants:
//   0: kAdditive        — plusLighter ink composition + additive blend state
//   1: kPremultiplied   — fragment output is premultiplied

#include <metal_stdlib>
using namespace metal;

constant bool kAdditive [[function_constant(0)]];
constant bool kPremultiplied [[function_constant(1)]];

struct CanvasUniforms {
    float2 canvas;          // canvas size in points
    float2 contentOffset;   // whole-scene offset in points (outro exit travel)
    float  contentOpacity;  // whole-scene alpha
    float  pad0;
    float  pad1;
    float  pad2;
    float4 edgeFade; // viewport top, bottom, top depth, bottom depth in points
};

struct GlyphInstance {
    float4 dest;    // x, y, w, h in points (top-left origin)
    float4 uv;      // u0, v0, u1, v1
    float4 base;    // straight linear rgb, color alpha
    float4 active;  // straight linear rgb, color alpha
    float4 sweep;   // boundary (points inside the glyph), feather, baseOpacity, activeOpacity
    float4 params;  // x: mode (0 base, 1 smooth, 2 discrete, 3 active), yzw reserved
};

struct GlyphVaryings {
    float4 position [[position]];
    float2 uv;
    float2 local;
    float2 size;
    float4 base;
    float4 active;
    float4 sweep;
    float  mode;
    float2 edgeDistance;
};

// Interpolate both distances separately so a single quad can span both fades.
static inline float2 lyrics_edge_distance(float y, float4 edges) {
    return float2(edges.z > 0.0 ? (y - edges.x) / edges.z : 1.0,
                  edges.w > 0.0 ? (edges.y - y) / edges.w : 1.0);
}

static inline float lyrics_edge_opacity(GlyphVaryings in) {
    return smoothstep(0.0, 1.0, min(in.edgeDistance.x, in.edgeDistance.y));
}

static inline float4 lyrics_clip_position(float2 point, float2 canvas) {
    return float4(point.x / canvas.x * 2.0 - 1.0,
                  1.0 - point.y / canvas.y * 2.0,
                  0.0, 1.0);
}

// MARK: - Instanced glyphs

vertex GlyphVaryings lyrics_glyph_vertex(uint vertexID [[vertex_id]],
                                         uint instanceID [[instance_id]],
                                         constant GlyphInstance *instances [[buffer(0)]],
                                         constant CanvasUniforms &uniforms [[buffer(1)]])
{
    const float2 corners[4] = { float2(0.0, 0.0), float2(1.0, 0.0),
                                float2(0.0, 1.0), float2(1.0, 1.0) };
    const GlyphInstance glyph = instances[instanceID];
    const float2 corner = corners[vertexID];
    const float2 point = glyph.dest.xy + corner * glyph.dest.zw + uniforms.contentOffset;

    GlyphVaryings out;
    out.position = lyrics_clip_position(point, uniforms.canvas);
    out.edgeDistance = lyrics_edge_distance(point.y, uniforms.edgeFade);
    out.uv = mix(glyph.uv.xy, glyph.uv.zw, corner);
    out.local = corner * glyph.dest.zw;
    out.size = glyph.dest.zw;
    out.base = glyph.base;
    out.active = glyph.active;
    out.sweep = glyph.sweep;
    out.mode = glyph.params.x;
    return out;
}

// Computes the straight-albedo ink colour and its coverage for one glyph pixel.
static inline float4 lyrics_glyph_ink(GlyphVaryings in, float mask, float opacity)
{
    float weight;
    if (in.mode < 0.5) {
        weight = 0.0;
    } else if (in.mode < 1.5) {
        const float boundary = in.sweep.x;
        const float feather = max(in.sweep.y, 0.0005);
        weight = 1.0 - smoothstep(boundary - 0.5 * feather, boundary + 0.5 * feather, in.local.x);
    } else if (in.mode < 2.5) {
        weight = in.local.x <= in.sweep.x ? 1.0 : 0.0;
    } else {
        weight = 1.0;
    }

    const float sourceAlpha = clamp(in.active.a * in.sweep.w * weight, 0.0, 1.0);
    const float destAlpha = clamp(in.base.a * in.sweep.z, 0.0, 1.0);

    float alpha;
    float3 rgb;
    if (kAdditive) {
        alpha = min(1.0, sourceAlpha + destAlpha);
        rgb = min(float3(alpha), in.active.rgb * sourceAlpha + in.base.rgb * destAlpha)
            / max(alpha, 1e-5);
    } else {
        alpha = sourceAlpha + destAlpha * (1.0 - sourceAlpha);
        rgb = (in.active.rgb * sourceAlpha + in.base.rgb * destAlpha * (1.0 - sourceAlpha))
            / max(alpha, 1e-5);
    }
    return float4(rgb, alpha * mask * opacity * lyrics_edge_opacity(in));
}

fragment float4 lyrics_glyph_fragment(GlyphVaryings in [[stage_in]],
                                      texture2d<float> atlas [[texture(0)]],
                                      constant CanvasUniforms &uniforms [[buffer(0)]])
{
    constexpr sampler glyphSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float mask = atlas.sample(glyphSampler, in.uv).r;
    const float4 ink = lyrics_glyph_ink(in, mask, uniforms.contentOpacity);
    if (kAdditive || kPremultiplied) {
        return float4(ink.rgb * ink.a, ink.a);
    }
    return ink;
}

// MARK: - Surface blend modes

struct BlendUniforms {
    int mode;
    float pad0;
    float pad1;
    float pad2;
};

static inline float lyrics_luminance(float3 color) {
    return dot(color, float3(0.30, 0.59, 0.11));
}

static inline float3 lyrics_clip_color(float3 color) {
    const float l = lyrics_luminance(color);
    const float lo = min3(color.r, color.g, color.b);
    const float hi = max3(color.r, color.g, color.b);
    if (lo < 0.0) { color = l + (color - l) * l / max(l - lo, 1e-5); }
    if (hi > 1.0) { color = l + (color - l) * (1.0 - l) / max(hi - l, 1e-5); }
    return color;
}

static inline float3 lyrics_set_luminance(float3 color, float l) {
    return lyrics_clip_color(color + (l - lyrics_luminance(color)));
}

static inline float lyrics_saturation(float3 color) {
    return max3(color.r, color.g, color.b) - min3(color.r, color.g, color.b);
}

static inline float3 lyrics_set_saturation(float3 color, float s) {
    const float lo = min3(color.r, color.g, color.b);
    const float hi = max3(color.r, color.g, color.b);
    if (hi > lo) {
        return (color - lo) * s / (hi - lo);
    }
    return float3(0.0);
}

// CGBlendMode.plusLighter on an opaque canvas. Both arguments are in
// display space and the source already includes coverage.
static inline float3 lyrics_plus_lighter(float3 dst, float3 source)
{
    return min(float3(1.0), dst + source);
}

/// Separable + non-separable blend functions, matching `compositeInk`.
static inline float3 lyrics_blend_rgb(float3 d, float3 s, int mode)
{
    switch (mode) {
        case 2: return max(float3(0.0), d + s - 1.0);           // plusDarker
        case 3: return d + s - d * s;                           // screen
        case 4: return select(2.0 * d * s, 1.0 - 2.0 * (1.0 - d) * (1.0 - s), d >= 0.5); // overlay
        case 5: return max(d, s);                               // lighten
        case 6: return min(d, s);                               // darken
        case 7: return d * s;                                   // multiply
        case 8: { // colorDodge
            const float3 denom = max(float3(1e-5), 1.0 - s);
            const float3 dodge = min(float3(1.0), d / denom);
            return select(dodge, float3(1.0), s >= 0.999);
        }
        case 9: return lyrics_set_luminance(lyrics_set_saturation(s, lyrics_saturation(d)), lyrics_luminance(d)); // saturation
        default: return s;                                      // normal
    }
}

/// Display-space transfer functions.
///
/// Core Animation composites layers in the display's gamma space, so a
/// `plusLighter` layer adds its colours as the eye sees them. Blending the same
/// values in linear light lifts the dark channels of a saturated backdrop much
/// faster and reads as grey. The surface blend therefore happens in gamma space
/// and converts back, which is what the layer-based renderer produced.
static inline float3 lyrics_linear_to_gamma(float3 color) {
    const float3 clamped = max(color, float3(0.0));
    return select(1.055 * pow(clamped, float3(1.0 / 2.4)) - 0.055,
                  clamped * 12.92,
                  clamped <= 0.0031308);
}

static inline float3 lyrics_gamma_to_linear(float3 color) {
    const float3 clamped = max(color, float3(0.0));
    return select(pow((clamped + 0.055) / 1.055, float3(2.4)),
                  clamped / 12.92,
                  clamped <= 0.04045);
}

/// Premultiplied source-over with the selected blend function against an
/// opaque destination, evaluated in display space.
static inline float4 lyrics_blend_over(float4 dst, float4 src, int mode)
{
    const float3 d = lyrics_linear_to_gamma(dst.rgb / max(dst.a, 1e-5));
    const float3 s = lyrics_linear_to_gamma(src.rgb);
    const float sa = src.a;
    // The canvas target is opaque: every path returns display space color at
    // unit alpha, and transparency is carried by the layers drawn before it.
    if (mode == 1) {
        const float3 additive = lyrics_plus_lighter(d, s * sa);
        return float4(lyrics_gamma_to_linear(additive), 1.0);
    }
    const float3 blended = lyrics_blend_rgb(d, s, mode);
    const float3 c = sa * blended + (1.0 - sa) * d;
    return float4(lyrics_gamma_to_linear(c), 1.0);
}

fragment float4 lyrics_glyph_fragment_blend(GlyphVaryings in [[stage_in]],
                                            texture2d<float> atlas [[texture(0)]],
                                            constant CanvasUniforms &uniforms [[buffer(0)]],
                                            constant BlendUniforms &blend [[buffer(1)]],
                                            float4 framebuffer [[color(0)]])
{
    constexpr sampler glyphSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float mask = atlas.sample(glyphSampler, in.uv).r;
    const float4 ink = lyrics_glyph_ink(in, mask, uniforms.contentOpacity);
    return lyrics_blend_over(framebuffer, ink, blend.mode);
}

fragment float4 lyrics_blur_composite_blend(GlyphVaryings in [[stage_in]],
                                            texture2d<float> source [[texture(0)]],
                                            constant float &opacity [[buffer(0)]],
                                            constant BlendUniforms &blend [[buffer(1)]],
                                            float4 framebuffer [[color(0)]])
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float4 sampled = source.sample(linearSampler, in.local / in.size) * (opacity * lyrics_edge_opacity(in));
    if (sampled.a <= 1e-5) { return framebuffer; }
    // The blur pyramid stores premultiplied ink; the blend functions expect a
    // straight colour and apply the alpha themselves.
    const float alpha = max(sampled.a, 1e-5);
    const float4 src = float4(sampled.rgb / alpha, sampled.a);
    return lyrics_blend_over(framebuffer, src, blend.mode);
}

// MARK: - Rect / fullscreen quads

vertex GlyphVaryings lyrics_rect_vertex(uint vertexID [[vertex_id]],
                                        constant float4 &rect [[buffer(0)]],
                                        constant CanvasUniforms &uniforms [[buffer(1)]])
{
    const float2 corners[4] = { float2(0.0, 0.0), float2(1.0, 0.0),
                                float2(0.0, 1.0), float2(1.0, 1.0) };
    const float2 corner = corners[vertexID];
    const float2 point = rect.xy + corner * rect.zw + uniforms.contentOffset;

    GlyphVaryings out;
    out.position = lyrics_clip_position(point, uniforms.canvas);
    out.edgeDistance = lyrics_edge_distance(point.y, uniforms.edgeFade);
    out.uv = (rect.xy + corner * rect.zw) / uniforms.canvas;
    out.local = corner * rect.zw;
    out.size = rect.zw;
    out.base = float4(0.0);
    out.active = float4(0.0);
    out.sweep = float4(0.0);
    out.mode = 0.0;
    return out;
}

// MARK: - Blur pyramid

// 13-tap downsample (standard bloom filter): a wide, smooth box that keeps the
// blurred text free of the aliasing a single bilinear minification produces.
fragment float4 lyrics_downsample(GlyphVaryings in [[stage_in]],
                                  texture2d<float> source [[texture(0)]])
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 texel = 1.0 / float2(source.get_width(), source.get_height());
    const float2 uv = in.uv;
    const float4 a = source.sample(linearSampler, uv + texel * float2(-1.0, -1.0));
    const float4 b = source.sample(linearSampler, uv + texel * float2( 0.0, -1.0));
    const float4 c = source.sample(linearSampler, uv + texel * float2( 1.0, -1.0));
    const float4 d = source.sample(linearSampler, uv + texel * float2(-1.0,  0.0));
    const float4 e = source.sample(linearSampler, uv);
    const float4 f = source.sample(linearSampler, uv + texel * float2( 1.0,  0.0));
    const float4 g = source.sample(linearSampler, uv + texel * float2(-1.0,  1.0));
    const float4 h = source.sample(linearSampler, uv + texel * float2( 0.0,  1.0));
    const float4 i = source.sample(linearSampler, uv + texel * float2( 1.0,  1.0));
    const float4 j = source.sample(linearSampler, uv + texel * float2(-0.5, -0.5));
    const float4 k = source.sample(linearSampler, uv + texel * float2( 0.5, -0.5));
    const float4 l = source.sample(linearSampler, uv + texel * float2(-0.5,  0.5));
    const float4 m = source.sample(linearSampler, uv + texel * float2( 0.5,  0.5));
    float4 result = (a + c + g + i) * 0.03125;
    result += (b + d + f + h) * 0.0625;
    result += (j + k + l + m) * 0.125;
    result += e * 0.125;
    return result;
}

fragment float4 lyrics_blur_composite(GlyphVaryings in [[stage_in]],
                                      texture2d<float> source [[texture(0)]],
                                      constant float &opacity [[buffer(0)]])
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    return source.sample(linearSampler, in.local / in.size) * (opacity * lyrics_edge_opacity(in));
}

// MARK: - Analytic SDF shapes (hover pill, interlude dots)

struct ShapeUniforms {
    float4 color;   // straight linear rgb, alpha
    float4 params;  // x: radius, y: circle flag, z: opacity, w: device pixel in points
};

// MARK: - Per-row Gaussian blur

struct RowBlurUniforms {
    float2 direction;
    int tapCount;
};

fragment float4 lyrics_row_blur(GlyphVaryings in [[stage_in]],
                                texture2d<float> source [[texture(0)]],
                                constant RowBlurUniforms &uniforms [[buffer(0)]],
                                constant float2 *samples [[buffer(1)]])
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_zero, filter::linear);
    const float2 texel = 1.0 / float2(source.get_width(), source.get_height());
    const float2 step = uniforms.direction * texel;
    float4 sum = float4(0.0);
    for (int tap = 0; tap < uniforms.tapCount; ++tap) {
        const float2 sample = samples[tap];
        sum += source.sample(linearSampler, in.uv + step * sample.x) * sample.y;
    }
    return sum;
}

// MARK: Emphasis glow

// Cubic B-spline reconstruction has a continuous slope across texel
// boundaries. Group adjacent spline weights for four bilinear lookups.
static inline float4 lyrics_sample_halo(texture2d<float> halo, float2 uv)
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_zero, filter::linear);
    const float2 size = float2(halo.get_width(), halo.get_height());
    const float2 grid = uv * size - 0.5;
    const float2 index = floor(grid);
    const float2 t = grid - index;
    const float2 u = 1.0 - t;
    const float2 w0 = u * u * u / 6.0;
    const float2 w1 = (4.0 + t * t * (3.0 * t - 6.0)) / 6.0;
    const float2 w2 = (4.0 + u * u * (3.0 * u - 6.0)) / 6.0;
    const float2 w3 = t * t * t / 6.0;
    const float2 lowerWeight = w0 + w1;
    const float2 upperWeight = w2 + w3;
    const float2 lower = (index - 0.5 + w1 / lowerWeight) / size;
    const float2 upper = (index + 1.5 + w3 / upperWeight) / size;
    const float4 a = halo.sample(linearSampler, lower);
    const float4 b = halo.sample(linearSampler, float2(upper.x, lower.y));
    const float4 c = halo.sample(linearSampler, float2(lower.x, upper.y));
    const float4 d = halo.sample(linearSampler, upper);
    return lowerWeight.y * (a * lowerWeight.x + b * upperWeight.x)
         + upperWeight.y * (c * lowerWeight.x + d * upperWeight.x);
}

fragment float4 lyrics_glow_accumulate(GlyphVaryings in [[stage_in]],
                                       texture2d<float> coarse [[texture(0)]],
                                       constant float &weight [[buffer(0)]])
{
    return lyrics_sample_halo(coarse, in.uv) * weight;
}

fragment float4 lyrics_glow_composite(GlyphVaryings in [[stage_in]],
                                      texture2d<float> halo [[texture(0)]],
                                      constant float &exposure [[buffer(0)]])
{
    // Transparent surface: leave a bounded premultiplied halo for the host.
    const float4 light = lyrics_sample_halo(halo, in.local / in.size) * exposure;
    return light * (lyrics_edge_opacity(in) / (1.0 + light.a));
}

fragment float4 lyrics_glow_composite_blend(GlyphVaryings in [[stage_in]],
                                            texture2d<float> halo [[texture(0)]],
                                            constant float &exposure [[buffer(0)]],
                                            float4 framebuffer [[color(0)]])
{
    const float4 light = lyrics_sample_halo(halo, in.local / in.size);
    const float strength = light.a * exposure;
    if (strength <= 1e-5) { return framebuffer; }
    const float3 tint = light.rgb / light.a;
    const float3 dst = max(framebuffer.rgb / max(framebuffer.a, 1e-5), float3(0.0));

    // Dark ink palettes use a shadow rather than a light emitter.
    if (max3(tint.r, tint.g, tint.b) < 0.10) {
        const float toe = 0.055;
        const float3 start = sqrt(dst + toe);
        const float3 delta = sqrt(min(dst, tint) + toe) - start;
        const float room = abs(lyrics_luminance(delta));
        const float3 shadow = start + delta * (strength / (max(room, 0.10) + strength / 0.75));
        return mix(framebuffer, float4(max(float3(0.0), shadow * shadow - toe) * framebuffer.a, framebuffer.a),
                   lyrics_edge_opacity(in));
    }

    // Display-space plusLighter, like the surface blend. Attenuate the
    // emitter as local brightness rises, independently of the ink mode.
    const float3 base = lyrics_linear_to_gamma(dst);
    const float brightness = saturate(lyrics_luminance(base));
    const float headroom = (1.0 - brightness) * (1.0 - 0.45 * brightness);
    // A single scalar shoulder preserves the tint of the emitted light.
    // Only Plus Lighter clamps individual channels at the display limit.
    const float gain = headroom * (5.2 * strength / (1.0 + 6.7 * strength));
    const float3 emission = lyrics_linear_to_gamma(tint) * gain;
    const float3 lit = lyrics_gamma_to_linear(lyrics_plus_lighter(base, emission)) * framebuffer.a;
    return float4(mix(framebuffer.rgb, lit, lyrics_edge_opacity(in)), framebuffer.a);
}

// MARK: Compact drawable

struct CompactPixel {
    float4 color [[color(1)]];
};

// Core Animation unpremultiplies a linear layer before it converts to display
// space. An 8-bit layer is taken as it is, so it has to hold display-space
// colour times coverage. An `_srgb` target would encode the product instead
// and make every soft edge too bright.
fragment CompactPixel lyrics_compact_encode(GlyphVaryings in [[stage_in]],
                                            constant float2 &origin [[buffer(0)]],
                                            float4 canvas [[color(0)]])
{
    const float alpha = saturate(canvas.a);
    if (alpha <= 0.0) { return { float4(0.0) }; }
    const float3 linear = canvas.rgb / canvas.a;
    const float3 p3 = float3(dot(linear, float3(0.82246197, 0.17753803, 0.0)),
                             dot(linear, float3(0.03319420, 0.96680580, 0.0)),
                             dot(linear, float3(0.01708263, 0.07239744, 0.91051993)));
    const float4 value = float4(saturate(lyrics_linear_to_gamma(p3)) * alpha, alpha) * 255.0;
    // Fixed per pixel of the full view, so still frames never shimmer. One
    // threshold for all channels keeps colour within coverage. Values that
    // 8 bits can represent, such as clear and solid ink, stay exact.
    const float2 pixel = floor(in.position.xy) + origin;
    const float noise = fract(52.9829189 * fract(dot(pixel, float2(0.06711056, 0.00583715))));
    return { floor(value + mix(1.0 / 256.0, 1.0 - 1.0 / 256.0, noise)) / 255.0 };
}

// MARK: Offscreen capture

fragment float4 lyrics_present_fragment(GlyphVaryings in [[stage_in]],
                                        texture2d<float> source [[texture(0)]])
{
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float4 sampleValue = source.sample(linearSampler, in.uv);
    const float alpha = max(sampleValue.a, 1e-5);
    const float3 straight = clamp(sampleValue.rgb / alpha, 0.0, 1.0);
    const float3 encoded = select(1.055 * pow(straight, float3(1.0 / 2.4)) - 0.055,
                                  straight * 12.92,
                                  straight <= 0.0031308);
    return float4(encoded * sampleValue.a, sampleValue.a);
}

static inline float4 lyrics_sdf_ink(GlyphVaryings in, constant ShapeUniforms &uniforms)
{
    const float2 halfSize = in.size * 0.5;
    const float2 p = in.local - halfSize;
    float distance, aa;
    if (uniforms.params.y > 0.5) {
        distance = length(p) - uniforms.params.x;
        // Isotropic edge width keeps diagonals as sharp as the four poles.
        aa = 0.75 * uniforms.params.w;
    } else {
        const float2 q = abs(p) - max(halfSize - uniforms.params.x, float2(0.0));
        distance = length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - uniforms.params.x;
        aa = max(fwidth(distance), 1e-5);
    }
    const float coverage = 1.0 - smoothstep(-aa, aa, distance);
    return float4(uniforms.color.rgb, uniforms.color.a * coverage * uniforms.params.z * lyrics_edge_opacity(in));
}

fragment float4 lyrics_sdf_fragment(GlyphVaryings in [[stage_in]],
                                    constant ShapeUniforms &uniforms [[buffer(0)]])
{
    return lyrics_sdf_ink(in, uniforms);
}

/// Pills and interlude dots follow the surface blend mode, the same way the
/// glyphs do.
fragment float4 lyrics_sdf_fragment_blend(GlyphVaryings in [[stage_in]],
                                          constant ShapeUniforms &uniforms [[buffer(0)]],
                                          constant BlendUniforms &blend [[buffer(1)]],
                                          float4 framebuffer [[color(0)]])
{
    return lyrics_blend_over(framebuffer, lyrics_sdf_ink(in, uniforms), blend.mode);
}

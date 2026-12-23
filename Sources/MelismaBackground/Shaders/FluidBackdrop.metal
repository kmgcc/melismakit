#include <metal_stdlib>
using namespace metal;

// MARK: - Shared ABI Structs (Strictly 16-byte aligned)

struct SilkMeshVertex {
    float4 foldAAndUV;  // xy = uniform overscan NDC A, zw = texCoord UV [0, 1]
    float4 foldBAndPad; // xy = pinch-wave NDC B, zw = (0, 1)
};

struct ArtworkBlendUniforms {
    float4 params;      // x = crossfadeProgress [0..1], yzw = unused
};

struct OrbitPassUniforms {
    float4 timingAndAspect; // x = time, y = aspect, z = pulseScale, w = dimAmount
    float4 grading;         // x = saturation, y = bassContrast, z = audioReactivity, w = 0
    float4 audioEnergy;     // x = bass, y = lowMid, z = midHigh, w = presence
};

struct GaussianBlurUniforms {
    float4 params;      // xy = one texel along the blurred axis in uv, z = tap count, w = unused
};

struct SilkMeshUniforms {
    float4 params;      // x = morphProgress [0..1], y = foldIntensity [0..1], z = mistLift, w = ditherStrength
    float4 tone;        // x = brightness [0.1..2.0], y = pauseRelax [0..1], z = ditherQuantStep (1 LSB), w = unused
};

constant float3 kRec709Luma = float3(0.2126, 0.7152, 0.0722);

// MARK: - Pass 0b: Lightweight Artwork Crossfade Blend

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 pos;
    pos.x = (vid == 2) ? 3.0 : -1.0;
    pos.y = (vid == 1) ? 3.0 : -1.0;

    FullscreenOut out;
    out.position = float4(pos, 0.0, 1.0);
    out.uv = float2(pos.x * 0.5 + 0.5, 0.5 - pos.y * 0.5);
    return out;
}

fragment float4 artwork_blend_fragment(
    FullscreenOut in [[stage_in]],
    texture2d<float> previousArt [[texture(0)]],
    texture2d<float> currentArt [[texture(1)]],
    sampler linearSampler [[sampler(0)]],
    constant ArtworkBlendUniforms& u [[buffer(0)]]
) {
    float t = clamp(u.params.x, 0.0, 1.0);
    float3 prevColor = previousArt.sample(linearSampler, in.uv).rgb;
    float3 currColor = currentArt.sample(linearSampler, in.uv).rgb;
    return float4(mix(prevColor, currColor, t), 1.0);
}

// MARK: - Pass 1a: Multi-Scale Instanced Offset Rotating Composition

struct OrbitOut {
    float4 position [[position]];
    float2 uv;
    float instanceId;
};

vertex OrbitOut orbit_vertex(
    uint vid [[vertex_id]],
    uint iid [[instance_id]],
    constant OrbitPassUniforms& u [[buffer(0)]]
) {
    constexpr float2 quadCorners[6] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0, -1.0),
        float2( 1.0,  1.0),
        float2(-1.0,  1.0)
    };

    float2 corner = quadCorners[vid];
    float2 uv = float2(corner.x * 0.5 + 0.5, 0.5 - corner.y * 0.5);

    float time = u.timingAndAspect.x;
    float aspect = max(u.timingAndAspect.y, 0.05);
    float pulseScale = max(u.timingAndAspect.z, 0.5);

    float angle0 = time * (2.0 * M_PI_F / 115.0);

    float layerScale;
    float layerAngle;
    float2 layerOffset;

    if (iid == 0) {
        // Layer 0: full-bleed base covering all 4 corners at any angle & aspect
        layerScale = 1.45 * pulseScale;
        layerAngle = angle0;
        layerOffset = float2(0.0, 0.0);
    } else if (iid == 1) {
        // Layer 1: contrasting color pool A
        layerScale = 0.84 * pulseScale;
        layerAngle = -time * (2.0 * M_PI_F / 74.0) + 1.1;
        layerOffset = float2(-0.28, 0.18);
    } else {
        // Layer 2: orbiting color pool B rotating on its own period AND orbiting Layer 0's phase
        layerScale = 0.80 * pulseScale;
        layerAngle = time * (2.0 * M_PI_F / 88.0) + 2.3;
        float2 baseOffset = float2(0.62, 0.58);
        float c0 = cos(angle0);
        float s0 = sin(angle0);
        layerOffset = float2(
            baseOffset.x * c0 - baseOffset.y * s0,
            baseOffset.x * s0 + baseOffset.y * c0
        );
    }

    float2 local = corner * layerScale;
    float c = cos(layerAngle);
    float s = sin(layerAngle);
    float2 world = float2(local.x * c - local.y * s, local.x * s + local.y * c) + layerOffset;

    // Aspect-preserving projection (longer half-axis = 1.0 in isotropic space)
    float2 ndc = (aspect >= 1.0)
        ? float2(world.x, world.y * aspect)
        : float2(world.x / aspect, world.y);

    OrbitOut out;
    out.position = float4(ndc, 0.0, 1.0);
    out.uv = uv;
    out.instanceId = float(iid);
    return out;
}

fragment float4 orbit_fragment(
    OrbitOut in [[stage_in]],
    texture2d<float> artworkTex [[texture(0)]],
    sampler linearSampler [[sampler(0)]],
    constant OrbitPassUniforms& u [[buffer(0)]]
) {
    // Operate directly in sRGB perceptual space for vivid, jewel-toned display grading
    float3 color = max(artworkTex.sample(linearSampler, in.uv).rgb, float3(0.0));

    float baseDim = clamp(u.timingAndAspect.w, 0.0, 0.95);
    float saturation = max(u.grading.x, 0.0);
    float bassContrast = max(u.grading.y, 0.1);
    float reactivity = max(u.grading.z, 0.0);
    float midHigh = u.audioEnergy.z;

    // 1. Gentle darkening FIRST (plus subtle layer depth nuance)
    float effectiveDim = clamp(baseDim + 0.008 * in.instanceId, 0.0, 0.95);
    color = mix(color, float3(0.0), effectiveDim);

    // 2. Subtle musical contrast around 0.5
    color = float3(0.5) + (color - float3(0.5)) * bassContrast;

    // 3. High Rec.709 saturation with gentle phrase-level breathing
    float effectiveSat = max(saturation + 0.15 * midHigh * reactivity, 0.0);
    float luma = dot(color, kRec709Luma);
    color = mix(float3(luma), color, effectiveSat);

    // 4. Preserve signed extended-gamut headroom in rgba16Float before wide Gaussian blur
    //    so complementary channels of saturated violets/golds don't clamp up and grey out.
    color = clamp(color, float3(-1.0), float3(2.5));
    return float4(color, 1.0);
}

// MARK: - Pass 1b: Separable Gaussian, One Axis per Pass

// `taps` holds (distance in texels, weight), the center first. Outside the
// texture everything is transparent; the mesh pass divides by alpha.
fragment float4 gaussian_blur_fragment(
    FullscreenOut in [[stage_in]],
    texture2d<half> source [[texture(0)]],
    constant GaussianBlurUniforms& u [[buffer(0)]],
    constant float2* taps [[buffer(1)]]
) {
    constexpr sampler zeroSampler(filter::linear, address::clamp_to_zero);
    const uint tapCount = uint(u.params.z);
    float4 sum = float4(source.sample(zeroSampler, in.uv)) * taps[0].y;
    for (uint i = 1; i < tapCount; ++i) {
        const float2 offset = u.params.xy * taps[i].x;
        sum += float4(source.sample(zeroSampler, in.uv + offset) + source.sample(zeroSampler, in.uv - offset)) * taps[i].y;
    }
    return sum;
}

// MARK: - Pass 2: Full-Screen Monotonic Pinch-Wave Mesh

struct SilkMeshOut {
    float4 position [[position]];
    float2 uv;
};

vertex SilkMeshOut silk_mesh_vertex(
    const device SilkMeshVertex* vertices [[buffer(0)]],
    constant SilkMeshUniforms& u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    SilkMeshVertex v = vertices[vid];
    float morphProgress = clamp(u.params.x, 0.0, 1.0);
    float foldIntensity = clamp(u.params.y, 0.0, 1.0);
    float pauseRelax = clamp(u.tone.y, 0.0, 1.0);

    // On pause (pauseRelax 0 -> 1), pinched curves smoothly unfold and expand outward 1.22x ("舒展")
    float2 unfoldedPos = v.foldAAndUV.xy * (1.0 + pauseRelax * 0.22);
    float2 pos = mix(unfoldedPos, v.foldBAndPad.xy, morphProgress * foldIntensity * (1.0 - pauseRelax));

    SilkMeshOut out;
    out.position = float4(pos, 0.0, 1.0);
    out.uv = v.foldAAndUV.zw;
    return out;
}

static inline float3 softClipHighlights(float3 c) {
    // Smooth C1 Reinhard knee above 0.85 -> asymptotes to 1.0; exact identity for <= 0.85
    float3 excess = max(c - float3(0.85), float3(0.0));
    float3 compressed = float3(0.85) + float3(0.15) * (excess / (excess + float3(0.15)));
    return select(c, compressed, c > float3(0.85));
}

static inline float3 tameHyperSaturatedGamut(float3 c) {
    // 1. Gently compress extreme HDR channel peaks while leaving <= 0.85 untouched
    c = softClipHighlights(c);

    // 2. Strictly hue-selective roll-off for fiery warm-red / tomato-orange into velvety smoky terracotta,
    //    leaving violet, purple, magenta, blue, and cyan completely untouched.
    float warmRedMask = smoothstep(0.08, 0.35, c.r - c.b) * (1.0 - smoothstep(0.06, 0.28, c.b - c.g));
    float redExcess = max(c.r - max(c.g, c.b), 0.0);
    float redT = warmRedMask * smoothstep(0.16, 0.62, redExcess);
    c.r -= redExcess * 0.42 * redT;
    c.g += 0.042 * redT;
    c.b += 0.036 * redT;

    // 3. High-threshold primary roll-off ONLY for extreme clipping pure electric blue
    float blueExcess = max(c.b - max(c.r, c.g), 0.0);
    float blueT = smoothstep(0.50, 0.90, blueExcess);
    c.b -= blueExcess * 0.18 * blueT;

    // 4. Smooth soft-knee ceiling around ~0.72 for extreme near-white covers,
    //    while normal colorful covers (luma 0.20...0.65) pass untouched.
    float luma = dot(c, kRec709Luma);
    constexpr float kneeStart = 0.66;
    constexpr float headroom = 0.06;
    if (luma > kneeStart) {
        float targetLuma = kneeStart + headroom * tanh((luma - kneeStart) / headroom);
        c *= (targetLuma / max(luma, 1e-4));
    }

    return max(c, float3(0.0));
}

fragment float4 silk_mesh_fragment(
    SilkMeshOut in [[stage_in]],
    texture2d<float> blurredTex [[texture(0)]],
    texture2d<float> blueNoiseTex [[texture(1)]],
    sampler linearSampler [[sampler(0)]],
    constant SilkMeshUniforms& u [[buffer(0)]]
) {
    // Unpremultiply the transparent-border Gaussian blur WITHOUT clamping signed extended-gamut values first
    float4 sampled = blurredTex.sample(linearSampler, in.uv);
    float3 rgb = sampled.rgb / max(sampled.a, 1e-3);

    // 1. Apply atmospheric mist lift BEFORE clamping negatives so saturated jewel hues stay pure
    //    while neutral blacks still lift cleanly into velvety dark slate.
    float mistLift = clamp(u.params.z, 0.0, 0.5);
    rgb = max(mix(rgb, float3(1.0), mistLift), float3(0.0));

    // 2. Analytic perceptual gamut taming & soft near-white ceiling
    rgb = tameHyperSaturatedGamut(rgb);

    // 3. Overall brightness scaling (clamped 0.1...2.0)
    float brightness = clamp(u.tone.x, 0.1, 2.0);
    rgb *= brightness;

    // 4. Full-resolution isotropic blue-noise dithering (±0.5 LSB * ditherStrength) for integer targets.
    //    Void-and-Cluster blue noise breaks 1-LSB quantization contours with half the amplitude and
    //    one-quarter the variance of ±1.0 LSB TPDF, avoiding visible grain while staying band-free.
    float ditherStrength = clamp(u.params.w, 0.0, 2.0);
    float quantStep = max(u.tone.z, 0.0);
    if (ditherStrength > 0.0 && quantStep > 0.0) {
        uint2 noiseCoord = uint2(in.position.xy) & 63u;
        float bn = blueNoiseTex.read(noiseCoord).r - 0.5;
        rgb += float3(bn * quantStep * ditherStrength);
    }

    rgb = clamp(rgb, float3(0.0), float3(1.0));
    return float4(rgb, 1.0);
}


// Converts the backdrop's perceptual (sRGB-encoded) output into the linear
// extended-sRGB space a shared MelismaStage canvas composites lyrics in.
fragment float4 backdrop_present_fragment(
    FullscreenOut in [[stage_in]],
    texture2d<float> source [[texture(0)]]
) {
    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const float4 sampled = source.sample(linearSampler, in.uv);
    const float3 linear = select(
        pow((sampled.rgb + 0.055) / 1.055, float3(2.4)),
        sampled.rgb / 12.92,
        sampled.rgb <= 0.04045
    );
    return float4(linear, 1.0);
}

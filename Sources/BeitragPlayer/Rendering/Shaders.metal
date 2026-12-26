#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 texCoord;
};

struct ColorUniforms {
    float3x3 colorMatrix;
    float3 yOffset;
    float brightness;
    float contrast;
    float saturation;
    float sharpness;
    float2 texelSize;
    float2 quadScale;
};

// Fullscreen triangle strip vertex shader with aspect-preserving quad scale.
vertex VertexOut videoVertex(
    uint vertexID [[vertex_id]],
    constant ColorUniforms &uniforms [[buffer(0)]]
) {
    const float2 positions[4] = {
        float2(-1.0, -1.0),
        float2( 1.0, -1.0),
        float2(-1.0,  1.0),
        float2( 1.0,  1.0)
    };
    const float2 texCoords[4] = {
        float2(0.0, 1.0),
        float2(1.0, 1.0),
        float2(0.0, 0.0),
        float2(1.0, 0.0)
    };

    VertexOut out;
    out.position = float4(positions[vertexID] * uniforms.quadScale, 0.0, 1.0);
    out.texCoord = texCoords[vertexID];
    return out;
}

static inline float3 sampleYCbCr(
    float2 uv,
    texture2d<float, access::sample> lumaTexture,
    texture2d<float, access::sample> chromaTexture,
    sampler linearSampler,
    constant ColorUniforms &uniforms
) {
    float y = lumaTexture.sample(linearSampler, uv).r;
    float2 cbcr = chromaTexture.sample(linearSampler, uv).rg;
    float3 yuv = float3(y, cbcr.r, cbcr.g) + uniforms.yOffset;
    return uniforms.colorMatrix * yuv;
}

// Zero-copy NV12 (CVPixelBuffer 420v / 420f) -> RGB fragment shader with
// lightweight unsharp mask and color grading on Apple Silicon GPUs.
fragment float4 videoFragment(
    VertexOut in [[stage_in]],
    texture2d<float, access::sample> lumaTexture [[texture(0)]],
    texture2d<float, access::sample> chromaTexture [[texture(1)]],
    constant ColorUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler linearSampler(
        mag_filter::linear,
        min_filter::linear,
        address::clamp_to_edge
    );

    float3 rgb = sampleYCbCr(in.texCoord, lumaTexture, chromaTexture, linearSampler, uniforms);

    // Optional CAS-inspired luminance sharpening (single-pass GPU).
    if (uniforms.sharpness > 0.001) {
        float2 dx = float2(uniforms.texelSize.x, 0.0);
        float2 dy = float2(0.0, uniforms.texelSize.y);

        float center = lumaTexture.sample(linearSampler, in.texCoord).r;
        float north  = lumaTexture.sample(linearSampler, in.texCoord - dy).r;
        float south  = lumaTexture.sample(linearSampler, in.texCoord + dy).r;
        float east   = lumaTexture.sample(linearSampler, in.texCoord + dx).r;
        float west   = lumaTexture.sample(linearSampler, in.texCoord - dx).r;

        float detail = (4.0 * center - (north + south + east + west)) * 0.25;
        rgb += detail * (uniforms.sharpness * 0.85);
    }

    // Contrast around mid-grey, then brightness.
    rgb = (rgb - 0.5) * uniforms.contrast + 0.5 + uniforms.brightness;

    // Saturation using Rec.709 luma weights.
    float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    rgb = mix(float3(luma), rgb, uniforms.saturation);

    return float4(clamp(rgb, 0.0, 1.0), 1.0);
}

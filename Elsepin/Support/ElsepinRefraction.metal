#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float capsuleDistance(float2 local, float2 halfSize) {
    float radius = min(halfSize.x, halfSize.y);
    float2 q = abs(local) - halfSize + radius;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - radius;
}

// Positions and sample offsets are in SwiftUI points. Only the underlying artwork enters the layer.
[[ stitchable ]] half4 elsepinRefraction(float2 position, SwiftUI::Layer layer, float4 bounds,
                                         float2 lensOrigin, float2 lensSize, float2 lightPoint) {
    half4 original = layer.sample(position);
    float2 halfSize = 0.5f * lensSize;
    float2 local = position - (bounds.xy + lensOrigin + halfSize);
    float distance = capsuleDistance(local, halfSize);
    float aa = max(fwidth(distance), 0.25f);
    if (distance > 18.0f) return original;

    float shadowDistance = capsuleDistance(local - float2(0.0f, 4.5f), halfSize);
    float shadow = 0.23f * (1.0f - smoothstep(0.0f, 13.0f, shadowDistance));
    half4 outside = half4(original.rgb * half(1.0f - shadow), original.a);
    if (distance >= aa) return outside;

    // Reference preset: edge 23, bend 4.00, RGB dispersion 0.24, zoom 1.00.
    float rim = max(4.0f, min(23.0f, min(halfSize.x, halfSize.y) * 0.9f));
    float depth = max(-distance, 0.0f);
    float t = saturate(depth / rim);
    float curve = 1.0f - sqrt(max(0.0f, 1.0f - (1.0f - t) * (1.0f - t)));
    float2 dx = float2(0.5f, 0.0f);
    float2 normal = float2(capsuleDistance(local + dx, halfSize) - capsuleDistance(local - dx, halfSize),
                           capsuleDistance(local + dx.yx, halfSize) - capsuleDistance(local - dx.yx, halfSize));
    normal /= max(length(normal), 0.0001f);
    float2 bend = -normal * (4.0f * rim * curve);
    float2 lo = bounds.xy + 0.5f;
    float2 hi = max(lo, bounds.xy + bounds.zw - 0.5f);
    float3 color = float3(layer.sample(clamp(position + bend * 0.76f, lo, hi)).r,
                          layer.sample(clamp(position + bend, lo, hi)).g,
                          layer.sample(clamp(position + bend * 1.24f, lo, hi)).b);

    // The label follows the artwork's light or dark theme. Keep the center transmissive.
    color = color * 1.03f + 0.012f;
    color -= max(color - 0.58f, 0.0f) * 0.7f;
    float2 ray = lightPoint - (lensOrigin + halfSize);
    float2 light = length(ray) > 0.5f ? normalize(ray) : float2(-0.6f, -0.8f);
    float facing = dot(normal, light);
    float facingLight = pow(max(facing, 0.0f), 5.0f) + 0.4f * pow(max(-facing, 0.0f), 5.0f);
    color += (0.10f + 0.90f * facingLight) * exp(-depth / 1.4f)
           + 0.18f * facingLight * exp(-depth / (rim * 0.32f));
    float coverage = 1.0f - smoothstep(-aa * 0.5f, aa * 0.5f, distance);
    return mix(outside, half4(half3(color), 1.0h), half(coverage));
}

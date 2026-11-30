#include <CoreImage/CoreImage.h>
using namespace metal;
extern "C" { namespace coreimage {
    float4 softenSkinLines(sample_t original, sample_t softened, float strength) {
        float3 weights = float3(0.2126f, 0.7152f, 0.0722f);
        float lum = dot(original.rgb, weights);
        float delta = dot(softened.rgb, weights) - lum;
        // Lift fine dark creases, retaining bright texture and strong boundaries.
        float gate = 1.0f - smoothstep(0.08f, 0.22f, abs(delta));
        float lift = max(0.0f, delta) * gate * strength * 0.8f;
        float3 color = original.rgb * (1.0f + lift / max(0.05f, lum));
        return float4(clamp(color, 0.0f, 1.0f), original.a);
    }

    // Smooth, bounded horizontal remapping. Nothing outside the ellipse moves.
    float2 reshapeBody(float2 center, float2 radius, float amount, destination dest) {
        float2 p = dest.coord();
        float2 delta = (p-center)/radius;
        float falloff = max(0.0f, 1.0f-dot(delta,delta));
        return float2(p.x + (p.x-center.x)*amount*falloff*falloff, p.y);
    }
    // Only lengthen the selected band; shift the upper part intact to preserve its shape.
    float2 lengthenLegs(float lower, float upper, float amount, destination dest) {
        float2 p = dest.coord();
        float extra = (upper-lower)*amount;
        if (p.y <= lower) return p;
        if (p.y < upper+extra) return float2(p.x, lower+(p.y-lower)/(1.0f+amount));
        return float2(p.x, p.y-extra);
    }
}}

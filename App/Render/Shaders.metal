#include <metal_stdlib>
#include "ShaderTypes.h"
using namespace metal;

struct Vertex { float4 position [[position]]; };

vertex Vertex immij_vertex(uint id [[vertex_id]]) {
    // One triangle that covers the viewport.
    return { float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0, 1) };
}

static bool inRect(int2 p, int4 r) {
    return all(p >= r.xy) && all(p < r.xy + r.zw);
}

// True on the line just outside `r`, `w` drawable pixels thick.
static bool onOutline(float2 pos, int4 r, constant ImmijUniforms &u, float w) {
    float2 lo = u.origin + float2(r.xy) * u.scale;
    float2 hi = lo + float2(r.zw) * u.scale;
    return all(pos > lo - w) && all(pos < hi + w) && !(all(pos > lo) && all(pos < hi));
}

// Premultiplied source over; fainter past the canvas edge so the canvas stays obvious.
static float3 blendTracing(float3 under, float4 over, constant ImmijUniforms &u, bool inside) {
    over *= u.tracingOpacity * (inside ? 1.0 : 0.35);
    return over.rgb + under * (1.0 - over.a);
}

fragment float4 immij_fragment(Vertex in [[stage_in]],
                               constant ImmijUniforms &u [[buffer(0)]],
                               constant uchar4 *palette [[buffer(1)]],
                               constant float4 *onionTints [[buffer(2)]],
                               texture2d_array<uint> layers [[texture(0)]],
                               texture2d_array<uint> onions [[texture(1)]],
                               texture2d<float> tracing [[texture(2)]],
                               texture2d<uint> highlight [[texture(3)]]) {
    float2 pos = in.position.xy;
    float2 imagePos = (pos - u.origin) / u.scale;
    int2 p = int2(floor(imagePos));
    bool inside = inRect(p, int4(0, 0, u.imageSize));
    float4 color = u.surround;

    // Sampled unconditionally: mip selection needs derivatives outside of branches.
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 uv = (imagePos - u.tracing.xy) / u.tracing.zw;
    float4 traced = tracing.sample(smooth, uv);
    // Cut exactly at the edge; filtering past it would look like misalignment.
    traced *= all(uv >= 0.0) && all(uv < 1.0) ? 1.0 : 0.0;

    if (inside) {
        if (u.flags & ImmijFlagTransparent) {
            // Screen-space squares stay readable at any zoom.
            int2 sq = int2(floor((pos - u.origin) / (8 * u.contentScale)));
            color = ((sq.x + sq.y) & 1) ? u.checkerB : u.checkerA;
        } else {
            color = float4(palette[0]) / 255.0;
        }
        if (u.flags & ImmijFlagTracingBelow) { color.rgb = blendTracing(color.rgb, traced, u, true); }

        for (int i = 0; i < u.onionCount; i++) {
            uint index = onions.read(uint2(p), uint(i)).r;
            if (index != 0) {
                float4 tint = onionTints[i];
                float3 c = mix(float4(palette[index]).rgb / 255.0, tint.rgb, 0.6);
                color.rgb = mix(color.rgb, c, tint.a);
            }
        }

        uint index = 0;
        for (int i = u.layerCount - 1; i >= 0 && index == 0; i--) {
            index = layers.read(uint2(p), uint(i)).r;
        }
        if ((u.flags & ImmijFlagCursor) && u.cursorIndex > 0 && inRect(p, u.cursor)) {
            index = uint(u.cursorIndex);
        }
        if (index != 0) { color = float4(palette[index]) / 255.0; }
        if (u.flags & ImmijFlagTracingAbove) { color.rgb = blendTracing(color.rgb, traced, u, true); }

        if ((u.flags & ImmijFlagFocus) && !inRect(p, u.focus)) { color.rgb = mix(color.rgb, u.surround.rgb, 0.6); }

        float2 fromEdge = pos - (u.origin + float2(p) * u.scale);
        bool2 edge = fromEdge < 1.0;
        if (u.flags & ImmijFlagHighlight) {
            int2 cell = p / u.tileSize;
            if (highlight.read(uint2(cell)).r != 0) {
                float2 lo = pos - (u.origin + float2(cell * u.tileSize) * u.scale);
                float2 hi = float2(u.tileSize) * u.scale - lo;
                float w = 1.5 * u.contentScale;
                if (any(lo < w) || any(hi < w)) { color.rgb = mix(color.rgb, float3(1.0, 0.62, 0.0), 0.85); }
            }
        }
        if (u.flags & ImmijFlagTileGrid) {
            bool2 tile = edge && (p % u.tileSize == 0) && (p != 0);
            if (any(tile)) { color.rgb = mix(color.rgb, float3(0.15, 0.55, 1.0), 0.75); }
        }
        if ((u.flags & ImmijFlagPixelGrid) && any(edge)) {
            color.rgb = mix(color.rgb, float3(0.5), 0.28);
        }
    } else if (u.flags & (ImmijFlagTracingBelow | ImmijFlagTracingAbove)) {
        color.rgb = blendTracing(color.rgb, traced, u, false);
    }

    if (u.flags & ImmijFlagTracingHandles) {
        float2 lo = u.origin + u.tracing.xy * u.scale, hi = lo + u.tracing.zw * u.scale;
        float w = u.contentScale;
        bool outer = all(pos > lo - w) && all(pos < hi + w), inner = all(pos > lo + w) && all(pos < hi - w);
        float3 blue = float3(0.04, 0.48, 1.0);
        if (outer && !inner) { color.rgb = blue; }
        float2 corner = min(abs(pos - lo), abs(pos - hi));
        bool2 nearLo = abs(pos - lo) < 5 * w, nearHi = abs(pos - hi) < 5 * w;
        if (all(nearLo || nearHi)) { color.rgb = any(corner > 3.5 * w) ? blue : float3(1); }
    }

    if ((u.flags & ImmijFlagSelection) && onOutline(pos, u.selection, u, u.contentScale)) {
        float dash = fmod(pos.x + pos.y + u.phase, 8 * u.contentScale);
        color = float4(float3(dash < 4 * u.contentScale ? 0.0 : 1.0), 1);
    }
    if (u.flags & ImmijFlagCursor) {
        // Black inner line, white outer line: visible over any artwork.
        if (onOutline(pos, u.cursor, u, 1)) { color = float4(0, 0, 0, 1); }
        else if (onOutline(pos, u.cursor, u, 2)) { color = float4(1); }
    }
    return float4(color.rgb, 1);
}

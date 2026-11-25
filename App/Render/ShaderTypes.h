#ifndef IMMIJ_SHADER_TYPES_H
#define IMMIJ_SHADER_TYPES_H
#include <simd/simd.h>

// Shared by Swift (bridging header) and Metal so the layouts can't drift apart.

enum {
    ImmijFlagTransparent = 1 << 0, // index 0 shows the checkerboard
    ImmijFlagPixelGrid   = 1 << 1,
    ImmijFlagTileGrid    = 1 << 2,
    ImmijFlagSelection   = 1 << 3,
    ImmijFlagCursor      = 1 << 4,
    ImmijFlagTracingBelow   = 1 << 5,
    ImmijFlagTracingAbove   = 1 << 6,
    ImmijFlagTracingHandles = 1 << 7,
    ImmijFlagFocus       = 1 << 8, // dim everything outside `focus`
    ImmijFlagHighlight   = 1 << 9, // outline cells marked in the highlight texture
};

typedef struct {
    simd_float2 origin;    // drawable position of the image's top-left pixel
    simd_int2 imageSize;
    simd_int4 cursor;      // x, y, width, height in image pixels
    simd_int4 selection;
    simd_int4 focus;
    simd_int2 tileSize;
    simd_float4 tracing;   // x, y, width, height in image pixels, fractional
    simd_float4 surround;  // colour outside the canvas
    simd_float4 checkerA;
    simd_float4 checkerB;
    float scale;           // drawable pixels per image pixel
    float phase;           // marching-ants offset in drawable pixels
    float contentScale;    // drawable pixels per point
    float tracingOpacity;
    int layerCount;
    int onionCount;
    int cursorIndex;       // palette index to preview under the brush, or -1
    int flags;
} ImmijUniforms;

#endif

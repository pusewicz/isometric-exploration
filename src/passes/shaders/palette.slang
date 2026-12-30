#ifndef PALETTE_SLANG
#define PALETTE_SLANG

#include "screen.slang"

[[vk::binding(TEXTURE_SLOT(9), 2)]]
Sampler2D<float4> palette_texture;

static const int TABLE_SHADES = 64;
static const int TABLE_COLUMNS = 8;
static const float TABLE_SIZE = 512.0;

int2 table_place(float3 color) {
  int3 shade = int3(saturate(color) * float(TABLE_SHADES - 1) + 0.5);
  return shade.xy + int2(shade.z % TABLE_COLUMNS, shade.z / TABLE_COLUMNS) * TABLE_SHADES;
}

float3 table_color(int2 at) {
  int2 part = at / TABLE_SHADES;
  int3 shade = int3(at - part * TABLE_SHADES, part.x + part.y * TABLE_COLUMNS);
  return float3(shade) / float(TABLE_SHADES - 1);
}

float3 palette_nearest(float3 color) {
  if (frame.counts.z <= frame.counts.w) {
    return color;
  }
  return palette_texture.SampleLevel((float2(table_place(color)) + 0.5) / TABLE_SIZE, 0.0).rgb;
}

#endif

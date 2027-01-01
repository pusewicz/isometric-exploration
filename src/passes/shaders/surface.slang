#ifndef SURFACE_SLANG
#define SURFACE_SLANG

#include "frame.slang"

struct Vertex_Input {
  float3 position : POSITION;
  float4 normal : NORMAL;
  float2 uv : UV;
  uint tone : TONE;
  float4 surface : SURFACE;
  float4 row_x : ROW_X;
  float4 row_y : ROW_Y;
  float4 row_z : ROW_Z;
  float4 tint : TINT;
  float4 params : PARAMS;
  uint flags : FLAGS;
  float3 next_position : NEXT_POSITION;
  float4 next_normal : NEXT_NORMAL;
}

struct Fragment_Input {
  float4 clip : SV_Position;
  float3 world : WORLD;
  float3 normal : NORMAL;
  float2 uv : UV;
  float4 color : COLOR;
  float4 tint : TINT;
  nointerpolation float4 surface : SURFACE;
  nointerpolation float4 params : PARAMS;
}

struct Surface {
  float3 albedo;
  float alpha;
  float3 normal;
  float glow;
  float shine;
  float height;
  int id;
  int kind;
}

#if !defined(VERTEX_STAGE) && (!defined(SCREEN_SLANG) || defined(OPENING_STAGE))
[[vk::binding(SURFACE_SLOT(0), 2)]]
Sampler2DArray<float4> tiles;

float4 tile(float2 uv, float layer) {
  return tiles.Sample(float3(uv, layer));
}
#endif

#endif

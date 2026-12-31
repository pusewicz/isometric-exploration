#ifndef DUST_SLANG
#define DUST_SLANG

#include "screen.slang"

static const int DUST_GRAIN = 0;
static const int DUST_WISP = 1;

struct Dust_Input {
  float4 clip : SV_Position;
  float3 world : WORLD;
  float2 uv : UV;
  nointerpolation float4 color : COLOR;
  nointerpolation float3 sun : SUN;
  nointerpolation float3 shape : SHAPE;
}

#endif

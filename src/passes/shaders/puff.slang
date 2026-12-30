#ifndef PUFF_SLANG
#define PUFF_SLANG

#include "screen.slang"

struct Puff_Input {
  float4 clip : SV_Position;
  float3 world : WORLD;
  float2 uv : UV;
  nointerpolation float2 life : LIFE;
  nointerpolation float3 tint : TINT;
  float3 sun : SUN;
  float3 above : ABOVE;
  float3 below : BELOW;
  float3 lamps : LAMPS;
  float3 toward_lamps : TOWARD_LAMPS;
}

#endif

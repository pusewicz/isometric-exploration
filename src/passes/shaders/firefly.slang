#ifndef FIREFLY_SLANG
#define FIREFLY_SLANG

#include "screen.slang"

static const float FIREFLY_LIGHT_REACH = 1.7;

struct Firefly_Input {
  float4 clip : SV_Position;
  float2 offset : OFFSET;
  nointerpolation float3 place : PLACE;
  nointerpolation float3 color : COLOR;
  nointerpolation float2 bloom : BLOOM;
}

#endif

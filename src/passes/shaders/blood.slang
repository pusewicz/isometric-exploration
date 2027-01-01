#ifndef BLOOD_SLANG
#define BLOOD_SLANG

#include "screen.slang"

struct Blood_Input {
  float4 clip : SV_Position;
  nointerpolation float3 place : PLACE;
  nointerpolation float3 along : ALONG;
  nointerpolation float3 up : UP;
  nointerpolation float3 across : ACROSS;
  nointerpolation float4 life : LIFE;
  nointerpolation float kind : KIND;
}

#endif

#ifndef PUFF_SHAPE_SLANG
#define PUFF_SHAPE_SLANG

#include "frame.slang"

static const float3 PUFF_COLOR = float3(0.64, 0.62, 0.60);

float puff_lump(float2 p, float phase, float age) {
  return fbm2(p * 1.5 + phase * 31.0 + 20.0 + float2(0.0, age * 0.8));
}

float puff_density(float2 p, float lump, float age) {
  float edge = 1.0 - length(p) - (lump - 0.35) * 0.9;
  return saturate(edge * 2.8) * saturate((1.0 - age) * 1.7);
}

float3 puff_normal(float2 p, float lump, float3 world) {
  float3 right = normalize(frame.axis_x.xyz);
  float3 toward = -normalize(view_direction(world));
  float3 up = normalize(cross(toward, right));
  float2 round = p + (lump - 0.5) * 0.8;
  return normalize(right * round.x - up * round.y + toward * sqrt(max(1.0 - dot(round, round), 0.1)));
}

#endif

#ifndef PARTICLES_SLANG
#define PARTICLES_SLANG

#include "screen.slang"

static const float2 CORNERS[6] = {float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1)};
static const float4 HIDDEN_CLIP = float4(2.0, 2.0, 2.0, 1.0);

float chance(float item, float cycle, float salt) {
  return hash3(float3(item, cycle, salt));
}

float2 around_camera(float2 part, float3 area) {
  return area.xy + (frac(part - area.xy / area.z + 0.5) - 0.5) * area.z;
}

float pixel_width(float3 world) {
  return frame.grid.w * widening(dot(world - frame.eye.xyz, frame.forward.xyz));
}

#endif

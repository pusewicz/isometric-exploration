#ifndef GAS_SLANG
#define GAS_SLANG

#include "screen.slang"

[[vk::binding(TEXTURE_SLOT(7), 2)]]
Sampler2D<float4> gas_texture;

static const int GAS_STEPS = 8;
static const float GAS_TOP = 1.7;
static const float GAS_LOW = 0.85;
static const float GAS_LONGEST = 5.0;
static const float GAS_THICKNESS = 2.6;
static const float3 GAS_THIN = float3(0.085, 0.235, 0.66);
static const float3 GAS_THICK = float3(0.16, 0.41, 0.94);

float gas_density(float3 at) {
  float2 uv = (at.xz - frame.gas.xy) * frame.gas.z;
  if (any(uv < 0.0) || any(uv > 1.0)) {
    return 0.0;
  }
  float2 gas = gas_texture.SampleLevel(uv, 0.0).rg;
  if (gas.r < 0.004) {
    return 0.0;
  }
  float top = lerp(GAS_LOW, GAS_TOP, gas.g);
  float3 place = float3(at.x * 2.1, at.y * 1.5 - beat() * 0.30, at.z * 2.1);
  float ragged = noise3(place) * 0.6 + noise3(place * 2.3 + 11.7) * 0.4;
  float layer = smoothstep(top, top * 0.2, at.y + (ragged - 0.5) * 0.9);
  return gas.r * layer * smoothstep(0.22, 0.70, ragged) * 1.4;
}

float4 gas_along(float3 world, float jitter) {
  float3 back = -normalize(view_direction(world));
  float path = min((GAS_TOP + 0.3 - world.y) / max(back.y, 0.05), GAS_LONGEST);
  if (frame.gas.w <= 0.0 || path <= 0.0) {
    return 0.0;
  }
  float stride = path / float(GAS_STEPS);
  float sum = 0.0;
  for (int i = 0; i < GAS_STEPS; i++) {
    sum += gas_density(world + back * (float(i) + jitter) * stride);
  }
  float cover = 1.0 - exp(-sum * stride * GAS_THICKNESS * frame.gas.w);
  return float4(lerp(GAS_THIN, GAS_THICK, cover * cover), cover);
}

#endif

#ifndef PLAN_SLANG
#define PLAN_SLANG

#include "frame.slang"

static const int CELLS = 256;
static const int SIDES = 8;
static const float3 GROUND_PAINT = float3(0.62, 0.56, 0.53);
static const int SHIFTS[SIDES] = {1, -1, -1, 1, -1, 1, 1, -1};

struct Plan {
  float3 paint;
  float opacity;
  float open;
}

float2 place_of(int2 cell) {
  return frame.sweep.xy + (float2(cell) + 0.5) * frame.sweep.z;
}

Plan plan_at(Texture2D<float4> plan, int2 cell) {
  int2 at = cell + frame.sweep_plan.xy;
  uint2 size;
  plan.GetDimensions(size.x, size.y);
  Plan found;
  found.paint = GROUND_PAINT * GROUND_PAINT;
  found.opacity = 0.0;
  found.open = 1.0;
  if (any(at < 0) || any(at >= int2(size))) {
    return found;
  }
  float4 texel = plan.Load(int3(at, 0));
  int bits = int(texel.a * 255.0 + 0.5);
  found.opacity = float(bits & 127) / 127.0;
  found.open = bits >= 128 ? 0.0 : 1.0;
  if (found.opacity > 0.0) {
    found.paint = texel.rgb * texel.rgb;
  }
  return found;
}

#endif

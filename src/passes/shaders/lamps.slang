#ifndef LAMPS_SLANG
#define LAMPS_SLANG

#include "screen.slang"

static const float FAINT_LAMP = 0.02;
static const int TRACED_LAMPS = 8;
static const uint TRACED_STEPS = 14u;

float lamp_facing(float3 normal, float3 offset, float distance) {
  return saturate(dot(normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
}

float lamp_reach(float distance, float radius) {
  return saturate(1.0 - distance / radius);
}

#endif

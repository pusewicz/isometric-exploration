#ifndef WATER_SLANG
#define WATER_SLANG

#include "screen.slang"

static const float RIPPLE_STEP = 0.08;
static const float RIPPLE_SLOPE = 0.032;
static const float RIPPLE_SHIFT = 1.3;
static const float WATER_GLINT = 1400.0;
static const float LEAST_REFLECTION = 0.42;
static const float3 WATER_TINT = float3(0.80, 0.98, 0.96);

float water_height(float2 at) {
  float2 slow = float2(beat() * 0.22, beat() * 0.13);
  float2 fast = float2(-beat() * 0.31, beat() * 0.37);
  float2 across = float2(at.x * 0.8 - at.y * 0.6, at.x * 0.6 + at.y * 0.8);
  return noise2(at * float2(1.9, 2.6) + slow + 50.0) * 0.65 + noise2(across * 4.7 + fast + 90.0) * 0.35;
}

float3 water_normal(float2 at) {
  float here = water_height(at);
  float2 slope = float2(water_height(at + float2(RIPPLE_STEP, 0.0)), water_height(at + float2(0.0, RIPPLE_STEP))) - here;
  slope *= look(11) * RIPPLE_SLOPE / RIPPLE_STEP;
  return normalize(float3(-slope.x, 1.0, -slope.y));
}

float3 water_color(float3 body, int2 at, float3 world, float depth, int id, float3 normal) {
  float unit = frame.grid.w * widening(depth);
  float3 right = normalize(frame.axis_x.xyz);
  float3 up = normalize(frame.axis_y.xyz);
  float3 lean = float3(normal.x, 0.0, normal.z) * RIPPLE_SHIFT;
  int2 shift = int2(floor(float2(dot(lean, right), -dot(lean, up)) / unit + 0.5)) * samples();
  int2 source = limit(at + shift);
  if (id_at(source) != id) {
    source = at;
  }
  float3 mirror = color_texture.SampleLevel(uv_of(source), 0.0).rgb * WATER_TINT;
  float toward = saturate(-dot(normal, normalize(view_direction(world))));
  float amount = saturate(lerp(LEAST_REFLECTION, 1.0, pow(1.0 - toward, 3.0)) * look(10));
  return lerp(body, mirror, amount);
}

#endif

#ifndef MIST_SLANG
#define MIST_SLANG

#include "screen.slang"

[[vk::binding(TEXTURE_SLOT(7), 2)]]
Sampler2D<float4> mist_texture;

static const int MIST_STEPS = 8;
static const float MIST_LONGEST = 18.0;
static const float MIST_THICKNESS = 0.55;
static const float MIST_WHITE = 0.62;
static const float GHOST_CLEAR = 0.85;

struct Mist {
  float3 light;
  float through;
}

float2 mist_side(float2 place) {
  float2 turn = frame.mist_color.zw;
  float2 away = place - frame.mist_area.xy;
  return float2(dot(away, turn), dot(away, float2(-turn.y, turn.x)));
}

float mist_density(float3 at) {
  float2 uv = at.xz * frame.mist_bounds.zw + frame.mist_bounds.xy;
  float amount = mist_texture.SampleLevel(uv, 0.0).r * frame.clock.w;
  if (amount < 0.01) {
    return 0.0;
  }
  float3 place = float3(at.x - frame.mist.z, at.y * 1.6 - beat() * 0.10, at.z - frame.mist.w);
  float ragged = noise3(place * 0.8) * 0.65 + noise3(place * 1.9 + 17.1) * 0.35;
  float top = frame.mist.y * (0.3 + 0.7 * saturate(amount)) * (0.5 + ragged);
  float layer = smoothstep(top, 0.0, at.y);
  return amount * layer * smoothstep(0.22, 0.80, ragged) * 1.6;
}

Mist mist_along(float3 world, float jitter) {
  Mist mist;
  mist.light = 0.0;
  mist.through = 1.0;
  float highest = frame.mist.y * 1.5;
  float3 back = -normalize(view_direction(world));
  float path = min((highest - world.y) / max(back.y, 0.05), MIST_LONGEST);
  if (frame.axis_x.w > 0.0) {
    path = min(path, length(frame.eye.xyz - world));
  }
  if (frame.mist.x <= 0.0 || path <= 0.0) {
    return mist;
  }
  float2 start = mist_side(world.xz);
  float2 end = mist_side(world.xz + back.xz * path);
  if (any(max(start, end) < -frame.mist_area.zw) || any(min(start, end) > frame.mist_area.zw)) {
    return mist;
  }
  float stride = path / float(MIST_STEPS);
  float3 shade = lerp(frame.ambient_down.rgb, frame.ambient_up.rgb, 0.75) * 0.9;
  float3 sun_color = frame.sun_color.rgb * cloud_light(world);
  sun_color = lerp(luma(sun_color).xxx, sun_color, frame.mist_color.x);
  float3 middle = 0.0;
  float weight = 0.0;
  for (int i = 0; i < MIST_STEPS; i++) {
    float3 at = world + back * (path - (float(i) + jitter) * stride);
    float density = mist_density(at) * frame.mist.x;
    if (density <= 0.0) {
      continue;
    }
    float kept = exp(-density * stride * MIST_THICKNESS);
    float part = mist.through * (1.0 - kept);
    float sun = has(SHADOWS) ? sun_tap(at, float3(0.0)) : 1.0;
    mist.light += (shade + sun_color * sun * 0.42) * part;
    mist.through *= kept;
    middle += at * part;
    weight += part;
  }
  if (weight > 0.002) {
    mist.light += lamp_glow(middle / weight) * weight * 0.5;
  }
  mist.light *= MIST_WHITE;
  return mist;
}

#endif

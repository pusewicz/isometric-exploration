#ifndef WET_SLANG
#define WET_SLANG

#include "rain.slang"

static const float3 MUD_TINT = float3(1.0, 0.94, 0.87);
static const float WET_EDGE = 0.18;
static const float MIRROR_POWER = 70.0;

struct Wet {
  float soaked;
  float film;
  float3 normal;
}

float rain_reach(float3 world, float3 normal) {
  float facing = smoothstep(-0.1, 0.5, -dot(normal, rain_direction()));
  if (facing <= 0.0) {
    return 0.0;
  }
  float2 ragged = (float2(noise2(world.xz * 2.3), noise2(world.xz * 2.3 + 40.0)) - 0.5) * 0.6;
  float sum = 0.0;
  for (int i = 0; i < 4; i++) {
    float2 side = float2((i & 1) != 0 ? 1.0 : -1.0, (i & 2) != 0 ? 1.0 : -1.0) * WET_EDGE;
    sum += rain_open(world + float3(ragged.x + side.x, 0.0, ragged.y + side.y), normal);
  }
  return sum * 0.25 * facing;
}

Wet wet_at(Pixel p) {
  Wet wet;
  wet.soaked = 0.0;
  wet.film = 0.0;
  wet.normal = p.normal;
  float amount = frame.wet.x;
  if (amount <= 0.0 || p.kind == WATER) {
    return wet;
  }
  if (p.kind == GROUND) {
    float level = amount * 1.6 - 0.3;
    float reach = rain_reach(p.world, p.normal);
    float low = smoothstep(0.62, 0.28, p.height);
    wet.soaked = reach * smoothstep(p.height - 0.25, p.height + 0.25, level);
    wet.film = reach * smoothstep(0.3, 0.9, amount) * (0.22 + 0.78 * low);
    wet.normal = normalize(lerp(p.normal, float3(0.0, 1.0, 0.0), wet.film * 0.7));
    return wet;
  }
  float3 middle = rain_direction() * -0.05 + p.world;
  float facing = smoothstep(-0.1, 0.5, -dot(p.normal, rain_direction()));
  float reach = rain_open(middle, p.normal) * facing * amount;
  wet.soaked = reach * (p.kind == FIGURE ? 0.45 : 0.75);
  wet.film = reach * (p.kind == FIGURE ? 0.08 : 0.15 + 0.6 * p.shine);
  return wet;
}

float3 wet_color(float3 albedo, float soaked) {
  return albedo * lerp(float3(1.0), MUD_TINT * (1.0 - frame.wet.y), soaked);
}

float3 wet_sky(Pixel p, Wet wet, float hidden) {
  float3 view = normalize(view_direction(p.world));
  float toward = saturate(-dot(wet.normal, view));
  float edge = 0.04 + 0.96 * pow(1.0 - toward, 5.0);
  float up = saturate(reflect(view, wet.normal).y * 1.4);
  float3 sky = frame.ambient_up.rgb * 1.5 + frame.sun_color.rgb * 0.12;
  return sky * edge * up * hidden * wet.film * frame.wet.z;
}

float wet_mirror(Pixel p, Wet wet, float3 toward) {
  float3 middle = normalize(toward - normalize(view_direction(p.world)));
  return pow(saturate(dot(wet.normal, middle)), MIRROR_POWER) * wet.film * frame.wet.w;
}

#endif

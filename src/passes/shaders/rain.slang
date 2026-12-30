#ifndef RAIN_SLANG
#define RAIN_SLANG

#include "screen.slang"

[[vk::binding(TEXTURE_SLOT(8), 2)]]
Sampler2D<float> rain_texture;

static const int RAIN_DROP = 0;
static const int RAIN_SPLASH = 1;
static const int RAIN_DRIP = 2;

struct Rain_Input {
  float4 clip : SV_Position;
  float3 world : WORLD;
  float2 uv : UV;
  nointerpolation float4 color : COLOR;
  nointerpolation float3 shape : SHAPE;
}

float3 rain_direction() {
  return normalize(float3(frame.rain.x, -1.0, frame.rain.y));
}

float3 rain_place(float3 world) {
  float4 clip = mul(frame.rain_projection, float4(world, 1.0));
  return float3(clip.xy * float2(0.5, -0.5) + 0.5, clip.z);
}

float rain_open(float3 world, float3 normal) {
  float3 moved = world + normal * frame.rain.z * 1.5 - rain_direction() * frame.rain.z * 2.0;
  float3 place = rain_place(moved);
  if (any(place.xy < 0.0) || any(place.xy > 1.0)) {
    return 1.0;
  }
  return abs(rain_texture.SampleLevel(place.xy, 0.0)) < place.z ? 0.0 : 1.0;
}

struct Rain_Hit {
  float3 at;
  bool hidden;
}

Rain_Hit rain_hit(float2 at) {
  Rain_Hit hit;
  hit.at = float3(at.x, 0.0, at.y);
  hit.hidden = false;
  float3 place = rain_place(hit.at);
  float depth = rain_texture.SampleLevel(saturate(place.xy), 0.0);
  if (abs(depth) < place.z) {
    hit.at -= rain_direction() * (place.z - abs(depth)) * frame.rain.w;
    hit.hidden = depth < 0.0;
  }
  return hit;
}

bool is_in_open_room(int2 at) {
  if (frame.room_size.w < 0.5) {
    return false;
  }
  float3 world = world_at(at, depth_at(at));
  float2 offset = world.xz - frame.room.xy;
  float2 along = frame.room.zw;
  float2 place = abs(float2(dot(offset, along), dot(offset, float2(-along.y, along.x))));
  return all(place < frame.room_size.xy) && world.y < frame.room_size.z;
}

#endif

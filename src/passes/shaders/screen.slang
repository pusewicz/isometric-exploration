#ifndef SCREEN_SLANG
#define SCREEN_SLANG

#include "frame.slang"

[[vk::binding(TEXTURE_SLOT(0), 2)]]
Sampler2D<float4> color_texture;
[[vk::binding(TEXTURE_SLOT(1), 2)]]
Sampler2D<float4> albedo_texture;
[[vk::binding(TEXTURE_SLOT(2), 2)]]
Sampler2D<float4> normal_texture;
[[vk::binding(TEXTURE_SLOT(3), 2)]]
Sampler2D<float4> material_texture;
[[vk::binding(TEXTURE_SLOT(4), 2)]]
Sampler2D<float> depth_texture;
[[vk::binding(TEXTURE_SLOT(5), 2)]]
Sampler2D<float> shadow_texture;
[[vk::binding(TEXTURE_SLOT(6), 2)]]
Sampler2D<float2> occlusion_texture;
[[vk::binding(TEXTURE_SLOT(10), 2)]]
Sampler2D<float4> swept_texture;

static const float FAR_DEPTH = 100000.0;

struct Pixel {
  int2 at;
  float3 albedo;
  float3 normal;
  float3 world;
  float depth;
  float glow;
  float shine;
  float height;
  int id;
  int kind;
  bool empty;
  bool whole;
}

int2 limit(int2 at) {
  return clamp(at, int2(0), int2(frame.size.xy) - 1);
}

float2 uv_of(int2 at) {
  return (float2(at) + 0.5) * frame.size.zw;
}

float depth_at(int2 at) {
  return depth_texture.SampleLevel(uv_of(limit(at)), 0.0);
}

float4 material_at(int2 at) {
  return material_texture.SampleLevel(uv_of(limit(at)), 0.0);
}

int id_at(int2 at) {
  return int(material_at(at).x * 255.0 + 0.5);
}

float3 world_at(int2 at, float depth) {
  float2 ndc = uv_of(at) * float2(2, -2) + float2(-1, 1);
  return frame.eye.xyz + (frame.axis_x.xyz * ndc.x + frame.axis_y.xyz * ndc.y) * widening(depth) + frame.forward.xyz * depth;
}

float3 screen_of(float3 world) {
  float4 clip = mul(frame.view_projection, float4(world, 1.0));
  return float3(clip.xy / clip.w * float2(0.5, -0.5) + 0.5, dot(world - frame.eye.xyz, frame.forward.xyz));
}

float pattern_at(int2 at) {
  return bayer4(at + int2(frame.grid.xy) * samples());
}

int2 native_of(int2 at) {
  return at / samples();
}

int2 middle_of(int2 at) {
  return native_of(at) * samples() + samples() / 2;
}

float sun_tap(float3 world, float3 normal) {
  float texel = frame.sun_color.w;
  float3 moved = world + normal * texel * 2.5 + frame.sun.xyz * texel * 2.0;
  float4 clip = mul(frame.sun_projection, float4(moved, 1.0));
  float2 uv = clip.xy * float2(0.5, -0.5) + 0.5;
  if (any(uv < 0.0) || any(uv > 1.0)) {
    return 1.0;
  }
  return shadow_texture.SampleLevel(uv, 0.0) < clip.z ? 0.0 : 1.0;
}

float lamp_visibility(float3 start, float3 lamp, float jitter) {
  float3 path = (lamp - start) * 0.92;
  float4 from = mul(frame.view_projection, float4(start, 1.0));
  float4 along = mul(frame.view_projection, float4(path, 0.0));
  float near = dot(start - frame.eye.xyz, frame.forward.xyz);
  float deeper = dot(path, frame.forward.xyz);
  static const int STEPS = 20;
  for (int i = 0; i < STEPS; i++) {
    float t = (float(i) + 0.2 + 0.7 * jitter) / float(STEPS);
    float4 clip = from + along * t;
    float3 q = float3(clip.xy / clip.w * float2(0.5, -0.5) + 0.5, near + deeper * t);
    if (any(q.xy < 0.0) || any(q.xy > 1.0)) {
      return 1.0;
    }
    float behind = q.z - depth_at(int2(q.xy * frame.size.xy));
    if (behind > 0.07 && behind < 1.1) {
      return 0.0;
    }
  }
  return 1.0;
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

Pixel pixel_at(int2 at) {
  at = limit(at);
  float2 uv = uv_of(at);
  float4 albedo = albedo_texture.SampleLevel(uv, 0.0);
  float4 material = material_texture.SampleLevel(uv, 0.0);
  Pixel p;
  p.at = at;
  p.albedo = albedo.rgb;
  float4 normal = normal_texture.SampleLevel(uv, 0.0);
  p.normal = normal.xyz;
  p.height = normal.w;
  p.depth = depth_texture.SampleLevel(uv, 0.0);
  p.empty = p.depth >= FAR_DEPTH * 0.5;
  p.world = world_at(at, p.depth);
  p.id = int(material.x * 255.0 + 0.5);
  p.shine = material.y;
  p.kind = int(material.z * 255.0 + 0.5);
  p.glow = material.w;
  p.whole = false;
  return p;
}

#endif

#ifndef FRAME_SLANG
#define FRAME_SLANG

#include "slots.slang"

static const int MAX_LIGHTS = 24;
static const int PALETTE_WORDS = 64;
static const int GUST_WAVES = 4;
static const int CLOTHS = 2;
static const int CLOTH_COLUMNS = 7;
static const int CLOTH_ROWS = 5;

static const uint SHADOWS = 1u << 0;
static const uint OCCLUSION = 1u << 1;
static const uint DITHER = 1u << 2;

static const int SOLID = 0;
static const int WATER = 2;
static const int UNLIT = 3;
static const int FIGURE = 4;
static const int GROUND = 8;
static const int CUTOUT = 9;
static const int FLAME = 10;
static const int EMBER = 11;
static const int LAMP_GLASS = 12;
static const int PAINT = 13;
static const int METAL = 14;

static const int MAX_MATERIALS = 128;

struct Light {
  float4 position_radius;
  float4 color_shadow;
}

struct Frame {
  float4x4 view_projection;
  float4x4 sun_projection;
  float4 eye;
  float4 forward;
  float4 axis_x;
  float4 axis_y;
  float4 size;
  float4 output;
  float4 grid;
  float4 clock;
  float4 sun;
  float4 sun_color;
  float4 ambient_up;
  float4 ambient_down;
  float4 outside;
  float4 occlusion;
  float4 cut;
  float4 cut_size;
  float4 mist;
  float4 mist_bounds;
  float4 mist_area;
  float4 mist_color;
  float4 tracks;
  float4 track_middle;
  float4 clouds;
  float4x4 rain_projection;
  float4 rain;
  float4 rain_area;
  uint4 rain_counts;
  float4 room;
  float4 room_size;
  float4 wet;
  float4 water;
  float4 wind;
  float4 gust_edges;
  float4 gusts[GUST_WAVES];
  float4 dust;
  uint4 dust_counts;
  float4 cloth_boxes[CLOTHS];
  float4 cloth_points[CLOTHS * CLOTH_COLUMNS * CLOTH_ROWS];
  float4 sweep;
  float4 sweep_powers;
  int4 sweep_plan;
  float4 gas;
  uint4 ghost;
  uint4 counts;
  float4 look[4];
  uint4 palette[PALETTE_WORDS];
  Light lights[MAX_LIGHTS];
  uint4 materials[MAX_MATERIALS / 2];
#ifdef RAY_STAGE
  float4 rays;
#endif
}

#ifdef VERTEX_STAGE
[[vk::binding(0, 1)]]
ConstantBuffer<Frame> frame;
#else
[[vk::binding(0, 3)]]
ConstantBuffer<Frame> frame;
#endif

bool has(uint feature) {
  return (frame.counts.x & feature) != 0;
}

float look(int index) {
  return frame.look[index / 4][index % 4];
}

float time() {
  return frame.clock.x;
}

bool is_mirror() {
  return frame.water.y > 0.5;
}

float beat() {
  return frame.clock.y;
}

float widening(float depth) {
  return 1.0 + (depth - frame.axis_y.w) * frame.axis_x.w;
}

float3 view_direction(float3 world) {
  float3 offset = world - frame.eye.xyz;
  float depth = dot(offset, frame.forward.xyz);
  return frame.forward.xyz + (offset - frame.forward.xyz * depth) * (frame.axis_x.w / widening(depth));
}

int samples() {
  return int(frame.grid.z + 0.5);
}

static const uint3 HASH_STEP = uint3(0x8da6b343u, 0xd8163841u, 0xcb1ab31fu);

uint4 hash_mixed(uint4 h) {
  h ^= h >> 13;
  h *= 0x5bd1e995u;
  h ^= h >> 15;
  return h;
}

float4 hash_values(uint4 h) {
  return float4(hash_mixed(h) & 0xffffffu) / 16777216.0;
}

uint hash_bits(uint3 v) {
  uint3 h = v * HASH_STEP;
  return hash_mixed(uint4(h.x ^ h.y ^ h.z)).x;
}

float hash1(float n) {
  return float(hash_bits(uint3(int3(int(floor(n)), 17, 59))) & 0xffffffu) / 16777216.0;
}

float hash2(float2 p) {
  return float(hash_bits(uint3(int3(int2(floor(p)), 7))) & 0xffffffu) / 16777216.0;
}

float hash3(float3 p) {
  return float(hash_bits(uint3(int3(floor(p)))) & 0xffffffu) / 16777216.0;
}

float noise2(float2 p) {
  float2 i = floor(p);
  float2 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  uint2 low = uint2(int2(i)) * HASH_STEP.xy;
  uint2 high = low + HASH_STEP.xy;
  float4 corners = hash_values(uint4(low.x, high.x, low.x, high.x) ^ uint4(low.y, low.y, high.y, high.y) ^ (7u * HASH_STEP.z));
  float2 rows = lerp(corners.xz, corners.yw, f.x);
  return lerp(rows.x, rows.y, f.y);
}

float noise3(float3 p) {
  float3 i = floor(p);
  float3 f = p - i;
  f = f * f * (3.0 - 2.0 * f);
  uint3 low = uint3(int3(i)) * HASH_STEP;
  uint3 high = low + HASH_STEP;
  uint4 plane = uint4(low.x, high.x, low.x, high.x) ^ uint4(low.y, low.y, high.y, high.y);
  float4 near = hash_values(plane ^ low.z);
  float4 far = hash_values(plane ^ high.z);
  float4 rows = lerp(float4(near.xz, far.xz), float4(near.yw, far.yw), f.x);
  float2 planes = lerp(rows.xz, rows.yw, f.y);
  return lerp(planes.x, planes.y, f.z);
}

float fbm2(float2 p) {
  return noise2(p) * 0.55 + noise2(p * 2.03 + 17.1) * 0.3 + noise2(p * 4.01 + 43.7) * 0.15;
}

float fbm3(float3 p) {
  return noise3(p) * 0.55 + noise3(p * 2.03 + 17.1) * 0.3 + noise3(p * 4.01 + 43.7) * 0.15;
}

static const float CLOUD_SCALE = 0.11;

float cloud_shade(float3 world) {
  float cover = frame.clouds.x;
  if (cover <= 0.0) {
    return 0.0;
  }
  if (cover >= 1.0) {
    return 1.0;
  }
  float2 above = world.xz - frame.sun.xz * (world.y / max(frame.sun.y, 0.1));
  float thick = fbm2((above - frame.clouds.zw) * CLOUD_SCALE + 80.0);
  float edge = 0.5 + (0.5 - cover) * 0.6;
  float shade = smoothstep(edge - 0.09, edge + 0.09, thick) * smoothstep(0.0, 0.25, cover);
  return max(shade, smoothstep(0.75, 1.0, cover));
}

float cloud_light(float3 world) {
  return lerp(1.0, frame.clouds.y, cloud_shade(world));
}

float gust_later(float2 place, float travelled) {
  float sum = 0.0;
  for (int i = 0; i < GUST_WAVES; i++) {
    float phase = frame.gusts[i].z - travelled * length(frame.gusts[i].xy);
    sum += frame.gusts[i].w * sin(dot(frame.gusts[i].xy, place) + phase);
  }
  return smoothstep(frame.gust_edges.x, frame.gust_edges.y, sum);
}

float gust_at(float2 place) {
  return gust_later(place, 0.0);
}

float gust_now(float2 place) {
  return gust_later(place, frame.wind.w);
}

static const float GROUND_BOUNCE = 0.17;

float3 bounce_light() {
  return frame.sun_color.rgb * saturate(frame.sun.y) * GROUND_BOUNCE;
}

float3 hazed(float3 color, float3 world) {
  if (frame.outside.w <= 0.0) {
    return color;
  }
  float far = smoothstep(14.0, 52.0, length(world - frame.eye.xyz)) * frame.outside.w;
  return lerp(color, frame.outside.rgb * frame.outside.rgb, far);
}

float3 lamp_glow(float3 at) {
  float3 sum = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    float reach = saturate(1.0 - length(frame.lights[i].position_radius.xyz - at) / frame.lights[i].position_radius.w);
    sum += frame.lights[i].color_shadow.rgb * reach * reach;
  }
  return sum;
}

float3 palette_color(int index) {
  uint word = frame.palette[index / 4][index % 4];
  return float3(float(word & 255u), float((word >> 8) & 255u), float((word >> 16) & 255u)) / 255.0;
}

float bayer4(int2 p) {
  static const int table[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
  return (float(table[(p.x & 3) + (p.y & 3) * 4]) + 0.5) / 16.0;
}

float luma(float3 c) {
  return dot(c, float3(0.299, 0.587, 0.114));
}

#endif

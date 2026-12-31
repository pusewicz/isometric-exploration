#define VERTEX_STAGE
#include "dust.slang"
#include "particles.slang"

static const float3 SALT = float3(0.66, 0.60, 0.50);
static const float GRAIN_SECONDS = 1.6;
static const float GRAIN_SPEED = 3.4;
static const float GRAIN_LENGTH = 0.09;
static const float GRAIN_HIGHEST = 0.75;
static const float WISP_SECONDS = 2.6;
static const float WISP_SPEED = 2.6;
static const float WISP_HEIGHT = 0.08;
static const float SHARE_FADE = 10.0;
static const float EDGE_FADE = 3.0;

float dust_share(float item, uint all) {
  return saturate((frame.dust.w - item / float(all)) * SHARE_FADE) * saturate(frame.dust.w * 2.0);
}

float dust_inside(float2 start) {
  float2 away = abs(start - frame.dust.xy);
  return saturate((frame.dust.z * 0.5 - max(away.x, away.y)) / EDGE_FADE);
}

Dust_Input dust_corner(float3 world, float2 uv, float3 lit_at, float alpha, float3 shape) {
  Dust_Input output;
  output.clip = alpha > 0.01 ? mul(frame.view_projection, float4(world, 1.0)) : HIDDEN_CLIP;
  output.world = world;
  output.uv = uv;
  output.color = float4(SALT * (frame.ambient_up.rgb + lamp_glow(lit_at) * 0.5), alpha);
  output.sun = SALT * frame.sun_color.rgb * cloud_light(lit_at) * 0.6;
  output.shape = shape;
  return output;
}

Dust_Input grain(float item, float2 corner) {
  float2 way = frame.wind.xy;
  float passed = time() / GRAIN_SECONDS + chance(item, 0.0, 31.0);
  float cycle = floor(passed);
  float age = frac(passed);
  float speed = GRAIN_SPEED * (0.7 + 0.6 * chance(item, cycle, 32.0)) * frame.wind.z;
  float2 start = around_camera(float2(chance(item, cycle, 33.0), chance(item, cycle, 34.0)), frame.dust.xyz);
  float2 ground = start + way * speed * (age - 0.5) * GRAIN_SECONDS;
  float lift = chance(item, cycle, 35.0);
  float hop = abs(sin((age * (1.0 + 2.0 * chance(item, cycle, 36.0)) + lift) * 3.1416));
  float3 head = float3(ground.x, 0.04 + GRAIN_HIGHEST * lift * lift * (0.4 + 0.6 * hop), ground.y);
  float3 tail = head - float3(way.x, 0.0, way.y) * speed * GRAIN_LENGTH * (0.5 + 0.8 * lift);
  float3 side = normalize(cross(head - tail, view_direction(head)));
  float alpha = gust_now(ground) * sin(age * 3.1416) * (0.35 + 0.4 * chance(item, cycle, 37.0));
  alpha *= dust_share(item, frame.dust_counts.z) * dust_inside(start);
  float3 world = lerp(head, tail, corner.y) + side * (corner.x - 0.5) * pixel_width(head);
  return dust_corner(world, corner, head, alpha, float3(float(DUST_GRAIN), 0.0, age));
}

Dust_Input wisp(float item, float2 corner) {
  float2 way = frame.wind.xy;
  float2 across = float2(-way.y, way.x);
  float passed = time() / WISP_SECONDS + chance(item, 0.0, 41.0);
  float cycle = floor(passed);
  float age = frac(passed);
  float speed = WISP_SPEED * (0.8 + 0.4 * chance(item, cycle, 42.0)) * frame.wind.z;
  float2 start = around_camera(float2(chance(item, cycle, 43.0), chance(item, cycle, 44.0)), frame.dust.xyz);
  float2 middle = start + way * speed * (age - 0.5) * WISP_SECONDS;
  float2 size = float2(3.0 + 3.0 * chance(item, cycle, 45.0), 0.8 + 0.7 * chance(item, cycle, 46.0));
  float2 place = middle + way * (corner.x - 0.5) * size.x + across * (corner.y - 0.5) * size.y;
  float alpha = gust_now(middle) * sin(age * 3.1416) * 0.42;
  alpha *= dust_share(item, frame.dust_counts.w) * dust_inside(start);
  float3 world = float3(place.x, WISP_HEIGHT, place.y);
  return dust_corner(world, corner, float3(middle.x, WISP_HEIGHT, middle.y), alpha, float3(float(DUST_WISP), chance(item, cycle, 47.0), age));
}

[shader("vertex")]
Dust_Input vertex_main(uint index : SV_VertexID) {
  float2 corner = CORNERS[index % 6u];
  int item = int(index / 6u);
  int grains = int(frame.dust_counts.x);
  if (item < grains) {
    return grain(float(item), corner);
  }
  return wisp(float(item - grains), corner);
}

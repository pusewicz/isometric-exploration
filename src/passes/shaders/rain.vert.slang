#define VERTEX_STAGE
#include "rain.slang"

static const float TOP = 12.0;
static const float FALL_SPEED = 17.0;
static const float DROP_SECONDS = 0.036;
static const float SPLASH_PERIOD = 0.46;
static const float2 SPLASH_SIZE = float2(0.17, 0.20);
static const float DRIP_CELL = 0.4;
static const float DRIP_LOWEST = 1.2;
static const float DRIP_FALL = 0.9;
static const float DRIP_GRAVITY = 20.0;
static const float NEAR_SURFACE = 0.35;
static const int DRIP_STEPS = 5;
static const float DRIP_REACH = 1.0;

static const float2 CORNERS[6] = {float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1)};

float chance(float item, float cycle, float salt) {
  return hash3(float3(item, cycle, salt));
}

float2 around_camera(float2 part) {
  float2 center = frame.rain_area.xy;
  float size = frame.rain_area.z;
  return center + (frac(part - center / size + 0.5) - 0.5) * size;
}

float pixel_width(float3 world) {
  return frame.grid.w * widening(dot(world - frame.eye.xyz, frame.forward.xyz));
}

bool is_seen(float3 world) {
  float3 place = screen_of(world);
  if (any(place.xy < 0.0) || any(place.xy > 1.0)) {
    return false;
  }
  return abs(depth_at(int2(place.xy * frame.size.xy)) - place.z) < NEAR_SURFACE;
}

bool is_figure(float3 world) {
  float4 material = material_at(int2(screen_of(world).xy * frame.size.xy));
  return int(material.z * 255.0 + 0.5) == FIGURE;
}

float3 rain_light(float3 world) {
  float3 sum = frame.ambient_up.rgb * 1.15 + frame.sun_color.rgb * cloud_light(world) * 0.35;
  for (int i = 0; i < int(frame.counts.y); i++) {
    float reach = saturate(1.0 - length(frame.lights[i].position_radius.xyz - world) / frame.lights[i].position_radius.w);
    sum += frame.lights[i].color_shadow.rgb * reach * reach * 0.7;
  }
  return sum;
}

Rain_Input nothing() {
  Rain_Input output;
  output.clip = float4(2.0, 2.0, 2.0, 1.0);
  output.world = 0.0;
  output.uv = 0.0;
  output.color = 0.0;
  output.shape = 0.0;
  return output;
}

Rain_Input streak(float3 head, float3 tail, float2 corner, float alpha, int kind) {
  float3 along = normalize(head - tail);
  float3 side = normalize(cross(along, view_direction(head)));
  Rain_Input output;
  output.world = lerp(head, tail, corner.y) + side * (corner.x - 0.5) * pixel_width(head);
  output.clip = mul(frame.view_projection, float4(output.world, 1.0));
  output.uv = corner;
  output.color = float4(rain_light(head), alpha);
  output.shape = float3(float(kind), 0.0, 0.0);
  return output;
}

Rain_Input drop(float item, float2 corner) {
  float speed = FALL_SPEED * (0.85 + 0.3 * chance(item, 0.0, 1.0));
  float fallen = time() * speed / TOP + chance(item, 0.0, 2.0);
  float cycle = floor(fallen);
  float height = TOP * (1.0 - frac(fallen));
  float2 ground = around_camera(float2(chance(item, cycle, 3.0), chance(item, cycle, 4.0)));
  if (rain_hit(ground).hidden) {
    return nothing();
  }
  float3 head = float3(ground.x - frame.rain.x * height, height, ground.y - frame.rain.y * height);
  float3 tail = head - rain_direction() * speed * DROP_SECONDS;
  return streak(head, tail, corner, 0.20 + 0.18 * chance(item, 0.0, 5.0), RAIN_DROP);
}

Rain_Input splash(float item, float2 corner) {
  float passed = time() / SPLASH_PERIOD + chance(item, 0.0, 6.0);
  float cycle = floor(passed);
  float age = frac(passed) * 2.0;
  if (age >= 1.0) {
    return nothing();
  }
  float3 world = rain_hit(around_camera(float2(chance(item, cycle, 7.0), chance(item, cycle, 8.0)))).at;
  if (!is_seen(world)) {
    return nothing();
  }
  float3 right = normalize(frame.axis_x.xyz);
  float3 up = normalize(frame.axis_y.xyz);
  float2 place = float2(corner.x * 2.0 - 1.0, corner.y * 1.4 - 0.4);
  Rain_Input output;
  output.world = world + right * place.x * SPLASH_SIZE.x + up * place.y * SPLASH_SIZE.y;
  output.clip = mul(frame.view_projection, float4(output.world, 1.0));
  output.world = world;
  output.uv = place;
  output.color = float4(rain_light(world), 0.62);
  output.shape = float3(float(RAIN_SPLASH), age, chance(item, cycle, 9.0));
  return output;
}

Rain_Input drip(int item, float2 corner) {
  int side = int(ceil(frame.rain_area.z / DRIP_CELL));
  float2 cell = floor(frame.rain_area.xy / DRIP_CELL) + float2(float(item % side), float(item / side)) - float(side / 2);
  float2 at = (cell + float2(hash3(float3(cell, 11.0)), hash3(float3(cell, 12.0)))) * DRIP_CELL;
  float3 top = rain_hit(at).at;
  if (top.y < DRIP_LOWEST || !is_seen(top) || is_figure(top)) {
    return nothing();
  }
  float2 inside = at;
  float2 outside = at;
  float3 bottom = top;
  bool found = false;
  for (int turn = 0; turn < 4 && !found; turn++) {
    float2 way = turn < 2 ? float2(turn == 0 ? 1.0 : -1.0, 0.0) : float2(0.0, turn == 2 ? 1.0 : -1.0);
    for (int i = 1; i <= DRIP_STEPS && !found; i++) {
      outside = at + way * DRIP_REACH * float(i) / float(DRIP_STEPS);
      bottom = rain_hit(outside).at;
      found = top.y - bottom.y > DRIP_FALL;
    }
  }
  if (!found) {
    return nothing();
  }
  for (int i = 0; i < 5; i++) {
    float2 middle = (inside + outside) * 0.5;
    float3 surface = rain_hit(middle).at;
    if (surface.y - bottom.y > DRIP_FALL) {
      inside = middle;
      top = surface;
    } else {
      outside = middle;
    }
  }
  float fall = sqrt(2.0 * (top.y - bottom.y) / DRIP_GRAVITY);
  float wait = (0.15 + 0.7 * hash3(float3(cell, 13.0))) / max(frame.rain_area.w, 0.1);
  float passed = frac(time() / (fall + wait) + hash3(float3(cell, 14.0))) * (fall + wait) - wait;
  float speed = DRIP_GRAVITY * max(passed, 0.0);
  float3 head = top - float3(0.0, 0.05 + speed * max(passed, 0.0) * 0.5, 0.0);
  float3 tail = head + float3(0.0, clamp(speed * 0.035, 0.05, 0.4), 0.0);
  return streak(head, float3(tail.x, min(tail.y, top.y), tail.z), corner, 0.7, RAIN_DRIP);
}

[shader("vertex")]
Rain_Input vertex_main(uint index : SV_VertexID) {
  float2 corner = CORNERS[index % 6u];
  int item = int(index / 6u);
  int drops = int(frame.rain_counts.x);
  int splashes = int(frame.rain_counts.y);
  if (item < drops) {
    return drop(float(item), corner);
  }
  if (item < drops + splashes) {
    return splash(float(item - drops), corner);
  }
  return drip(item - drops - splashes, corner);
}

#define RAY_STAGE
#include "rays.slang"

[[vk::binding(44, 2)]]
WTexture2D<float4> output;

static const int PROBES = 3;
static const float START_AWAY = 0.03;
static const float LEAF_AWAY = 0.4;
static const float LAMP_SIZE = 0.16;

float2 disc_place(int index) {
  float angle = float(index) * 2.399963;
  return float2(cos(angle), sin(angle)) * sqrt((float(index) + 0.5) / float(TRACED_STEPS));
}

uint is_open(Pixel p, float3 lamp, float room, int index) {
  float3 way = normalize(lamp - p.world);
  float3 side = normalize(cross(way, abs(way.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
  float2 offset = disc_place(int(TRACED_STEPS) - 1 - index) * LAMP_SIZE * frame.rays.x;
  float3 target = lamp + side * offset.x + cross(way, side) * offset.y;
  float3 start = p.world + p.normal * START_AWAY + way * (p.kind == CUTOUT ? LEAF_AWAY : 0.0);
  float3 path = target - start;
  float distance = length(path);
  return is_blocked(start, path / distance, max(distance - room, 0.0)) ? 0u : 1u;
}

uint open_rays(Pixel p, float3 lamp, float room) {
  uint open = 0u;
  for (int i = 0; i < PROBES; i++) {
    open += is_open(p, lamp, room, i);
  }
  if (open == 0u) {
    return 0u;
  }
  if (open == uint(PROBES)) {
    return TRACED_STEPS;
  }
  for (int i = PROBES; i < int(TRACED_STEPS); i++) {
    open += is_open(p, lamp, room, i);
  }
  return open;
}

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  Pixel p = pixel_at(int2(id.xy) * samples() + samples() / 2);
  uint4 found = 0u;
  bool lit = !p.empty && p.kind != UNLIT && p.kind != FLAME && p.kind != EMBER;
  int lamp = 0;
  for (int i = 0; lit && i < int(frame.counts.y) && lamp < TRACED_LAMPS; i++) {
    float shadow = frame.lights[i].color_shadow.w;
    if (shadow <= 0.5) {
      continue;
    }
    float3 offset = frame.lights[i].position_radius.xyz - p.world;
    float distance = length(offset);
    float reach = lamp_reach(distance, frame.lights[i].position_radius.w);
    if (reach * reach * lamp_facing(p.normal, offset, distance) > FAINT_LAMP) {
      uint open = 1u + open_rays(p, frame.lights[i].position_radius.xyz, shadow - 1.0);
      found[lamp >> 1] |= open << ((lamp & 1) * 4);
    }
    lamp++;
  }
  output.Store(id.xy, float4(found) / 255.0);
}

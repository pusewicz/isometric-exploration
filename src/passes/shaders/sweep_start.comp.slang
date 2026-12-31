#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2D<float4> plan;
[[vk::binding(1, 2)]]
Texture2D<float> shadow;
[[vk::binding(2, 2)]]
[format("rgba16f")]
WTexture2D<float4> matter;

static const float LAMP_SIZE = 0.45;
static const float LAMP_POWER = 3.2;
static const float WALL_HEIGHT = 1.2;
static const float WALL_STEP = 0.3;

float sun_at(float3 world) {
  if (!has(SHADOWS)) {
    return 1.0;
  }
  float4 clip = mul(frame.sun_projection, float4(world, 1.0));
  float2 place = clip.xy * float2(0.5, -0.5) + 0.5;
  if (any(place < 0.0) || any(place > 1.0)) {
    return 1.0;
  }
  return shadow.Load(int3(int2(place * frame.output.w), 0)) < clip.z ? 0.0 : 1.0;
}

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  int2 cell = int2(id.xy);
  Plan here = plan_at(plan, cell);
  float2 place = place_of(cell);
  float3 sun = frame.sun.xyz;
  float3 sunlight = frame.sun_color.rgb * cloud_light(float3(place.x, 0.0, place.y));
  float haze = frame.sweep_powers.w;
  float solid = here.opacity;
  float3 light = 0.0;
  if (solid < 1.0) {
    float lift = 0.05;
    light += sunlight * saturate(sun.y) * sun_at(float3(place.x, lift, place.y) + sun * lift) * haze * (1.0 - solid);
  }
  if (solid > 0.0) {
    float2 side = normalize(sun.xz + 1e-5) * WALL_STEP;
    light += sunlight * length(sun.xz) * 0.5 * sun_at(float3(place.x + side.x, WALL_HEIGHT, place.y + side.y)) * solid;
  }
  float3 emitted = light * here.paint * frame.sweep_powers.z;
  float through = (1.0 - haze) * (1.0 - solid);
  for (int i = 0; i < int(frame.counts.y); i++) {
    float away = length(frame.lights[i].position_radius.xz - place);
    float cover = saturate((LAMP_SIZE - away) / frame.sweep.z + 0.5);
    emitted = lerp(emitted, frame.lights[i].color_shadow.rgb * LAMP_POWER * frame.sweep_powers.x, cover);
    through *= 1.0 - cover;
  }
  matter.Store(id.xy, float4(emitted, here.open > 0.0 ? through + 2.0 : through));
}

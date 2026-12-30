#include "firefly.slang"

static const float LIGHT_POWER = 3.6;
static const float LIGHT_FALL = 3.0;
static const float3 BODY_COLOR = float3(1.0, 1.0, 0.6);
static const float BODY_POWER = 2.0;
static const float HALO_SIZE = 0.17;
static const float HALO_POWER = 0.5;
static const float GLOW_SIZE = 1.3;
static const float GLOW_POWER = 0.17;

float3 light_on(Pixel p, float3 place) {
  if (p.empty || p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER || p.kind == WATER) {
    return 0.0;
  }
  float3 offset = place - p.world;
  float distance = length(offset);
  float reach = saturate(1.0 - distance / FIREFLY_LIGHT_REACH);
  float facing = saturate(dot(p.normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
  return p.albedo * p.albedo * reach * reach * facing * LIGHT_POWER / (1.0 + distance * distance * LIGHT_FALL);
}

float bell(float away, float size) {
  float part = away / size;
  return exp(-part * part);
}

[shader("fragment")]
float4 fragment_main(Firefly_Input input) : SV_Target0 {
  float away = length(input.offset);
  if (away >= FIREFLY_LIGHT_REACH) {
    discard;
  }
  float far = saturate(1.0 - away / GLOW_SIZE);
  float3 bloom = input.color * (bell(away, HALO_SIZE) * HALO_POWER + far * far * far * GLOW_POWER);
  bloom += BODY_COLOR * luma(input.color) * bell(away, input.bloom.y) * BODY_POWER;
  float3 lit = light_on(pixel_at(int2(input.clip.xy)), input.place) * input.color;
  float3 color = lit + bloom * input.bloom.x;
  return float4(hazed(color, input.place) - hazed(float3(0.0), input.place), 0.0);
}

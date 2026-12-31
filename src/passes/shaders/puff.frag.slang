#include "puff.slang"

static const float3 PUFF_COLOR = float3(0.64, 0.62, 0.60);
static const float CARD_FADE = 5.0;
static const float PUFF_DEPTH = 0.35;

float puff_lump(float2 p, float phase, float age) {
  return fbm2(p * 1.5 + phase * 31.0 + 20.0 + float2(0.0, age * 0.8));
}

float puff_density(float2 p, float lump, float age) {
  float inside = 1.0 - length(p);
  float edge = inside - (lump - 0.35) * 0.9;
  return saturate(edge * 2.8) * saturate(inside * CARD_FADE) * saturate((1.0 - age) * 1.7);
}

float3 puff_normal(float2 p, float lump, float3 world) {
  float3 right = normalize(frame.axis_x.xyz);
  float3 toward = -normalize(view_direction(world));
  float3 up = normalize(cross(toward, right));
  float2 round = p + (lump - 0.5) * 0.8;
  return normalize(right * round.x - up * round.y + toward * sqrt(max(1.0 - dot(round, round), 0.1)));
}

[shader("fragment")]
float4 fragment_main(Puff_Input input) : SV_Target0 {
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  float room = depth_at(int2(input.clip.xy)) - depth;
  float reach = input.life.z * PUFF_DEPTH;
  if (room < -reach || (is_mirror() && input.world.y < frame.water.x)) {
    discard;
  }
  float age = input.life.x;
  float2 p = input.uv * 2.0 - 1.0;
  float lump = puff_lump(p, input.life.y, age);
  float alpha = puff_density(p, lump, age) * saturate(room / reach * 0.5 + 0.5);
  if (alpha <= 0.004) {
    discard;
  }
  float3 normal = puff_normal(p, lump, input.world);
  float3 light = lerp(input.below, input.above, normal.y * 0.5 + 0.5);
  light += input.sun * saturate(dot(normal, frame.sun.xyz));
  light += input.lamps * saturate(dot(normal, input.toward_lamps) * 0.5 + 0.35);
  float3 albedo = PUFF_COLOR * input.tint;
  return float4(hazed(albedo * albedo * light, input.world), alpha);
}

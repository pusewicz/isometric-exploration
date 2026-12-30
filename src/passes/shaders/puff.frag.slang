#include "puff.slang"
#include "puff_shape.slang"

[shader("fragment")]
float4 fragment_main(Puff_Input input) : SV_Target0 {
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  if (depth > depth_at(int2(input.clip.xy)) || (is_mirror() && input.world.y < frame.water.x)) {
    discard;
  }
  float age = input.life.x;
  float2 p = input.uv * 2.0 - 1.0;
  float lump = puff_lump(p, input.life.y, age);
  float alpha = puff_density(p, lump, age);
  if (alpha <= 0.004) {
    discard;
  }
  float3 normal = puff_normal(p, lump, input.world);
  float3 light = lerp(input.below, input.above, normal.y * 0.5 + 0.5) + input.sun * saturate(dot(normal, frame.sun.xyz));
  float3 albedo = PUFF_COLOR * input.tint;
  return float4(hazed(albedo * albedo * light, input.world), alpha);
}

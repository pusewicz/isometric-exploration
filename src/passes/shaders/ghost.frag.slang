#include "screen.slang"
#include "surface.slang"

static const float3 DEEP = float3(0.012, 0.075, 0.46);
static const float3 PALE = float3(0.16, 0.50, 1.10);
static const float3 HOLLOW = float3(0.004, 0.012, 0.05);
static const float THIN = 0.52;
static const float THICK = 0.92;

[shader("fragment")]
float4 fragment_main(Fragment_Input input) : SV_Target0 {
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  if (depth > depth_at(int2(input.clip.xy))) {
    discard;
  }
  float3 toward = -normalize(view_direction(input.world));
  float3 normal = normalize(input.normal);
  float rim = pow(1.0 - saturate(abs(dot(normal, toward))), 1.4);
  float3 place = float3(input.world.x, input.world.y * 0.8 - beat() * 0.5, input.world.z);
  float wisps = noise3(place * 2.6);
  float tone = saturate(input.color.r);
  float hollow = 1.0 - smoothstep(0.02, 0.10, tone);
  float light = 0.35 + 0.65 * saturate(normal.y * 0.5 + 0.5);
  float3 color = lerp(DEEP, PALE, saturate(rim * 0.85 + tone * light * 0.75 + (wisps - 0.5) * 0.3));
  color = lerp(color, HOLLOW, hollow);
  float fade = smoothstep(0.08, 0.42, input.uv.y + (wisps - 0.5) * 0.16);
  float alpha = lerp(THIN, THICK, saturate(rim + tone * 0.35)) * fade;
  alpha = max(alpha, hollow * THICK * fade);
  return float4(color * input.tint.rgb, alpha);
}

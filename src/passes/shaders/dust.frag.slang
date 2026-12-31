#include "dust.slang"

static const float WISP_BEND = 0.16;

float wisp_shape(float2 at, float seed, float age) {
  float offset = seed * 512.0;
  float across = at.y - 0.5 + (noise2(float2(at.x * 3.0 + offset, age * 2.0)) - 0.5) * WISP_BEND * 2.0;
  float edge = saturate(1.0 - abs(across) * 2.4) * smoothstep(0.0, 0.3, at.x) * smoothstep(1.0, 0.7, at.x);
  float torn = noise2(float2(at.x * 5.0 + offset, across * 9.0 + offset + age * 1.5));
  return edge * smoothstep(0.3, 0.75, torn);
}

[shader("fragment")]
float4 fragment_main(Dust_Input input) : SV_Target0 {
  int2 at = int2(input.clip.xy);
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  if (depth > depth_at(at) || is_in_open_room(at)) {
    discard;
  }
  float alpha = input.color.a;
  if (int(input.shape.x + 0.5) == DUST_WISP) {
    if (int(material_at(at).z * 255.0 + 0.5) == WATER) {
      discard;
    }
    alpha *= wisp_shape(input.uv, input.shape.y, input.shape.z);
  } else {
    alpha *= 1.0 - 0.8 * input.uv.y;
  }
  if (alpha <= 0.01) {
    discard;
  }
  float visible = has(SHADOWS) ? sun_tap(input.world, float3(0.0)) : 1.0;
  return float4(input.color.rgb + input.sun * visible, alpha);
}

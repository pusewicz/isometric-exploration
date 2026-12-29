#include "rain.slang"

static const int BEADS = 4;
static const float SPLASH_FLAT = 0.37;

float splash_shape(float2 at, float age, float seed) {
  float around = length(float2(at.x, at.y / SPLASH_FLAT));
  float broken = noise2(at * 7.0 + seed * 512.0);
  float ring = abs(around - (0.2 + 0.7 * age)) < 0.15 ? smoothstep(0.35, 0.6, broken) : 0.0;
  float shape = 0.55 * ring * (1.0 - age);
  if (age < 0.25) {
    shape = max(shape, around < 0.32 ? 0.8 : 0.0);
  }
  for (int i = 0; i < BEADS; i++) {
    float part = hash3(float3(seed * 4096.0, float(i), 21.0));
    float side = (float(i) + 0.5) / float(BEADS) * 2.0 - 1.0 + (part - 0.5) * 0.4;
    float2 bead = float2(side * (0.15 + 0.7 * age), (1.4 + 2.4 * part) * age * (1.0 - age));
    float2 offset = abs(at - bead);
    shape = max(shape, offset.x < 0.065 && offset.y < 0.065 ? 0.9 - age * 0.6 : 0.0);
  }
  return shape;
}

[shader("fragment")]
float4 fragment_main(Rain_Input input) : SV_Target0 {
  int kind = int(input.shape.x + 0.5);
  int2 at = int2(input.clip.xy);
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  float alpha = input.color.a;
  if (kind == RAIN_SPLASH) {
    alpha *= splash_shape(input.uv, input.shape.y, input.shape.z);
  } else {
    if (depth > depth_at(at) || is_in_open_room(at)) {
      discard;
    }
    alpha *= 1.0 - 0.75 * input.uv.y;
    if (kind == RAIN_DROP) {
      alpha *= rain_open(input.world, float3(0.0));
    }
  }
  if (alpha <= 0.01) {
    discard;
  }
  return float4(input.color.rgb, alpha);
}

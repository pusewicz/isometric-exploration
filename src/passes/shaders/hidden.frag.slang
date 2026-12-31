#include "screen.slang"
#include "surface.slang"

static const float HIDDEN_DEPTH = 0.05;

[shader("fragment")]
float4 fragment_main(Fragment_Input input) : SV_Target0 {
  int2 at = int2(input.clip.xy);
  float4 material = material_at(at);
  int kind = int(material.z * 255.0 + 0.5);
  float depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  bool other = int(material.x * 255.0 + 0.5) != (int(input.params.x + 0.5) & 255);
  bool firm = kind != GROUND && kind != CUTOUT && kind != FLAME && kind != WATER;
  return float4(other && firm && depth - depth_at(at) > HIDDEN_DEPTH ? 1.0 : 0.0, 1.0, 0.0, 1.0);
}

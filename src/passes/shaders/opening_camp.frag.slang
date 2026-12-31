#define OPENING_STAGE
#include "light.slang"
#include "occlusion.slang"
#include "scene_camp.slang"
#include "surface_fragment.slang"

[shader("fragment")]
float4 fragment_main(Fragment_Input input) : SV_Target0 {
  Surface s = surface_read(input);
  float opening = opening_at(input);
  if (opening <= 0.0 || opening >= 1.0) {
    discard;
  }
  Pixel p;
  p.at = int2(input.clip.xy);
  p.albedo = saturate(s.albedo);
  p.normal = s.normal;
  p.world = input.world;
  p.depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  p.glow = s.glow;
  p.shine = s.shine;
  p.height = s.height;
  p.id = s.id;
  p.kind = s.kind;
  p.empty = false;
  p.whole = false;
  if (p.depth > depth_at(p.at)) {
    discard;
  }
  float hidden = has(OCCLUSION) ? pow(occlusion_of(p, p.at & 1), frame.occlusion.y) : 1.0;
  return float4(light_with(p, hidden).rgb, 1.0 - opening);
}

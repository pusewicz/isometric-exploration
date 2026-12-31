#include "gas.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  int2 at = int2(position.xy);
  float4 ghost = color_texture.SampleLevel(uv_of(at), 0.0);
  float4 gas = gas_along(world_at(at, min(depth_at(at), frame.forward.w)), pattern_at(at));
  float behind = gas.a * (1.0 - ghost.a);
  float cover = ghost.a + behind;
  return float4((ghost.rgb * ghost.a + gas.rgb * behind) / max(cover, 0.0001), cover);
}

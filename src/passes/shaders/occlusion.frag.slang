#include "occlusion.slang"

[shader("fragment")]
float2 fragment_main(float4 position : SV_Position) : SV_Target0 {
  int2 native = int2(position.xy);
  Pixel p = pixel_at(native * samples() + samples() / 2);
  if (p.empty || p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    return float2(1.0, p.depth);
  }
  return float2(occlusion_of(p, (native + int2(frame.grid.xy)) & 1), p.depth);
}

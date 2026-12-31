#include "screen.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  return color_texture.SampleLevel(position.xy * frame.size.zw, 0.0);
}

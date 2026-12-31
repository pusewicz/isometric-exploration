#include "screen.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  return color_texture.SampleLevel(uv_of(int2(position.xy)), 0.0);
}

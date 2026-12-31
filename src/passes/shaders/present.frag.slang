#include "screen.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  float2 native = floor(position.xy / frame.output.z) + frame.clock.yw;
  float2 size = frame.size.xy / frame.grid.z;
  return float4(color_texture.SampleLevel((native + 0.5) / size, 0.0).rgb * frame.clock.z, 1.0);
}

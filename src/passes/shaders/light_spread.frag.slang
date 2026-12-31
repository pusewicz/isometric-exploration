#include "screen.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  float2 size = frame.size.xy / frame.grid.z;
  float4 light = color_texture.SampleLevel((float2(native_of(int2(position.xy))) + 0.5) / size, 0.0);
  if (light.a < 0.0) {
    discard;
  }
  return light;
}

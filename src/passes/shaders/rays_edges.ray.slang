#define RAY_STAGE
#include "light.slang"

[[vk::binding(TEXTURE_SLOT(13), 2)]]
Sampler2D<float4> whole_texture;
[[vk::binding(44, 2)]]
WTexture2D<float4> output;

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  int2 at = int2(id.xy);
  float2 size = frame.size.xy / frame.grid.z;
  float4 light = whole_texture.SampleLevel((float2(native_of(at)) + 0.5) / size, 0.0);
  output.Store(id.xy, light.a < 0.0 ? light_of(pixel_at(at)) : light);
}

#define RAY_STAGE
#include "light.slang"
#include "whole.slang"

[[vk::binding(44, 2)]]
WTexture2D<float4> output;

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  Pixel p = whole_at(int2(id.xy));
  output.Store(id.xy, p.whole ? light_of(p) : float4(0.0, 0.0, 0.0, NOT_WHOLE));
}

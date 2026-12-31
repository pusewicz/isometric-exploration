#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2D<float4> plan;
[[vk::binding(1, 2)]]
Texture2D<float4> matter;
[[vk::binding(2, 2)]]
Texture2D<float4> first;
[[vk::binding(3, 2)]]
[format("rgba16f")]
WTexture2D<float4> bounced;

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  int2 cell = int2(id.xy);
  Plan here = plan_at(plan, cell);
  float4 now = matter.Load(int3(cell, 0));
  float3 light = first.Load(int3(cell / COARSE, 0)).rgb;
  float caught = here.opacity * 2.0 + (1.0 - here.opacity) * frame.sweep_powers.w;
  bounced.Store(id.xy, float4(now.rgb + here.paint * light * caught * frame.sweep_powers.z, now.a));
}

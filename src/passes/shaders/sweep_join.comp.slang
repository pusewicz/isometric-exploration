#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2DArray<float4> sides;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2D<float4> swept;

static const float2 SIDE_WAY = float2(0.92388, 0.382683);

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  float4 sum = 0.0;
  float4 ways = 0.0;
  for (int side = 0; side < SIDES; side++) {
    float4 light = sides.Load(int4(int2(id.xy), side, 0)) / float(SIDES);
    float2 way = float2(side >= 4 ? SIDE_WAY.x : -SIDE_WAY.x, float(SHIFTS[side]) * SIDE_WAY.y);
    way = (side & 3) >= 2 ? way.yx : way;
    sum += light;
    ways += float4(way * luma(light.rgb), way * light.a);
  }
  swept.Store(id.xy, sum);
  swept.Store(id.xy + uint2(uint(CELLS), 0), ways);
}

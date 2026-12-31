#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2DArray<float4> beams;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2D<float4> swept;

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  uint3 size;
  beams.GetDimensions(size.x, size.y, size.z);
  float4 sum = 0.0;
  float4 ways = 0.0;
  for (int beam = 0; beam < SIDES * WAYS; beam++) {
    int side = beam / WAYS;
    float4 light = beams.Load(int4(int2(id.xy), beam, 0)) / float(SIDES);
    float2 way = normalize(float2(side >= 4 ? 1.0 : -1.0, float(SHIFTS[side]) * SLOPES[beam % WAYS]));
    way = (side & 3) >= 2 ? way.yx : way;
    sum += light;
    ways += float4(way * luma(light.rgb), way * light.a);
  }
  swept.Store(id.xy, sum);
  swept.Store(id.xy + uint2(size.x, 0), ways);
}

#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2DArray<float4> beams;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2D<float4> swept;

float2 way_of(int beam) {
  int side = beam * PAIR / WAYS;
  int first = beam * PAIR % WAYS;
  float2 sum = 0.0;
  float shares = 0.0;
  for (int way = first; way < first + PAIR; way++) {
    sum += normalize(float2(side >= 4 ? 1.0 : -1.0, float(SHIFTS[side]) * SLOPES[way])) * SHARES[way];
    shares += SHARES[way];
  }
  sum /= shares;
  return (side & 3) >= 2 ? sum.yx : sum;
}

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  float4 sum = 0.0;
  float4 ways = 0.0;
  for (int beam = 0; beam < BEAMS; beam++) {
    float4 light = beams.Load(int4(int2(id.xy), beam, 0)) / float(SIDES);
    float2 way = way_of(beam);
    sum += light;
    ways += float4(way * luma(light.rgb), way * light.a);
  }
  swept.Store(id.xy, sum);
  swept.Store(id.xy + uint2(uint(CELLS), 0), ways);
}

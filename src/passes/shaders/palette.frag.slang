#include "palette.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  float3 color = table_color(int2(position.xy));
  float best = 1e9;
  float3 result = color;
  for (int i = int(frame.counts.w); i < int(frame.counts.z); i++) {
    float3 candidate = palette_color(i);
    float3 offset = candidate - color;
    float score = dot(offset * offset, float3(2.0, 4.0, 2.6));
    if (score < best) {
      best = score;
      result = candidate;
    }
  }
  return float4(result, 1.0);
}

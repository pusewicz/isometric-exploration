#include "palette.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  float3 color = table_color(int2(position.xy));
  float best = 1e9;
  float3 result = color;
  for (int i = int(frame.counts.w); i < int(frame.ghost.x); i++) {
    float3 candidate = palette_color(i);
    float score = palette_distance(candidate, color);
    if (score < best) {
      best = score;
      result = candidate;
    }
  }
  return float4(result, 1.0);
}

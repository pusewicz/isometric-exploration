#include "screen.slang"

[shader("fragment")]
float2 fragment_main(float4 position : SV_Position) : SV_Target0 {
  int2 native = int2(position.xy);
  Pixel p = pixel_at(native * samples() + samples() / 2);
  if (p.empty || p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    return float2(1.0, p.depth);
  }
  int2 odd = (native + int2(frame.grid.xy)) & 1;
  float angle = (float(odd.x * 2 ^ odd.y * 3) + 0.5) / 4.0 * 6.283;
  float3 side = normalize(cross(p.normal, abs(p.normal.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
  float3 other = cross(p.normal, side);
  static const int COUNT = 16;
  float hidden = 0.0;
  for (int i = 0; i < COUNT; i++) {
    float t = (float(i) + 0.5) / float(COUNT);
    float around = angle + float(i) * 2.399963;
    float high = 1.0 - t * 0.88;
    float wide = sqrt(1.0 - high * high);
    float reach = frame.occlusion.x * ((i & 1) == 0 ? 0.32 : 1.0) * (0.35 + 0.65 * hash1(float(i) * 7.0));
    float3 direction = side * cos(around) * wide + other * sin(around) * wide + p.normal * high;
    float3 q = screen_of(p.world + p.normal * 0.02 + direction * reach);
    if (any(q.xy < 0.0) || any(q.xy > 1.0)) {
      continue;
    }
    float behind = q.z - depth_at(int2(q.xy * frame.size.xy));
    if (behind > 0.03) {
      hidden += smoothstep(reach * 3.0 + 0.4, reach, behind);
    }
  }
  return float2(saturate(1.0 - hidden / float(COUNT) * 1.5), p.depth);
}

#define RAY_STAGE
#include "rays.slang"

[[vk::binding(44, 2)]]
WTexture2D<float2> output;

static const int AROUND = 8;

float occlusion_from(Pixel p, int turn) {
  float reach = frame.occlusion.x * frame.rays.x;
  float3 from = p.world + p.normal * START_AWAY;
  float3 side = normalize(cross(p.normal, abs(p.normal.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
  float3 other = cross(p.normal, side);
  float hidden = 0.0;
  for (int i = 0; i < AROUND; i++) {
    int number = i * 4 + turn;
    float angle = float(number) * 2.399963;
    float wide = sqrt((float(number) + 0.5) / float(AROUND * 4));
    float3 way = (side * cos(angle) + other * sin(angle)) * wide + p.normal * sqrt(1.0 - wide * wide);
    float open = distance_along(from, way, reach, HIDES) / reach;
    hidden += (1.0 - open) * (1.0 - open * 0.5);
  }
  return saturate(1.0 - hidden / float(AROUND));
}

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  int2 native = int2(id.xy);
  Pixel p = pixel_at(native * samples() + samples() / 2);
  if (p.empty || p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    output.Store(id.xy, float2(1.0, p.depth));
    return;
  }
  int2 odd = (native + int2(frame.grid.xy)) & 1;
  output.Store(id.xy, float2(occlusion_from(p, odd.x * 2 ^ odd.y * 3), p.depth));
}

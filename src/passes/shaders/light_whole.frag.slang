#define TRACED_STAGE
#include "light.slang"

static const float SAME_NORMAL = 0.95;
static const float SAME_DEPTH = 0.12;
static const float SAME_PAINT = 0.1;
static const float NOT_WHOLE = -1.0;

Pixel whole_at(int2 native) {
  int count = samples();
  Pixel p = pixel_at(native * count + count / 2);
  if (p.kind == FLAME || p.kind == EMBER || p.kind == UNLIT || p.kind == WATER) {
    return p;
  }
  float3 albedo = 0.0;
  float3 normal = 0.0;
  float3 world = 0.0;
  float depth = 0.0;
  float height = 0.0;
  float shine = 0.0;
  float glow = 0.0;
  for (int y = 0; y < count; y++) {
    for (int x = 0; x < count; x++) {
      Pixel q = pixel_at(native * count + int2(x, y));
      bool same = q.id == p.id && q.kind == p.kind && q.empty == p.empty
                && dot(q.normal, p.normal) > SAME_NORMAL && abs(q.depth - p.depth) < SAME_DEPTH
                && abs(q.shine - p.shine) < SAME_PAINT && abs(q.glow - p.glow) < SAME_PAINT;
      if (!same && !(q.empty && p.empty)) {
        return p;
      }
      albedo += q.albedo * q.albedo;
      normal += q.normal;
      world += q.world;
      depth += q.depth;
      height += q.height;
      shine += q.shine;
      glow += q.glow;
    }
  }
  p.whole = true;
  if (p.empty) {
    return p;
  }
  float part = 1.0 / float(count * count);
  p.albedo = sqrt(albedo * part);
  p.normal = normalize(normal);
  p.world = world * part;
  p.depth = depth * part;
  p.height = height * part;
  p.shine = shine * part;
  p.glow = glow * part;
  return p;
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  Pixel p = whole_at(int2(position.xy));
  if (!p.whole) {
    return float4(0.0, 0.0, 0.0, NOT_WHOLE);
  }
  return light_of(p);
}

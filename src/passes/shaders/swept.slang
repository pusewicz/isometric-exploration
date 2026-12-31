#ifndef SWEPT_SLANG
#define SWEPT_SLANG

#include "screen.slang"

static const float SWEPT_STEP = 0.24;
static const float SWEPT_STEP_ABOVE = 1.3;
static const float SWEPT_LIMIT = 0.8;

struct Swept {
  float3 light;
  float sky;
  float part;
}

Swept swept_at(Pixel p) {
  Swept found;
  found.light = 0.0;
  found.sky = 1.0;
  found.part = 0.0;
  if (frame.sweep.w <= 0.0) {
    return found;
  }
  uint2 size;
  swept_texture.GetDimensions(size.x, size.y);
  float cells = float(size.y);
  float above = p.kind == FIGURE ? 0.0 : smoothstep(0.9, 1.6, p.world.y);
  float2 place = (p.world.xz + p.normal.xz * lerp(SWEPT_STEP, SWEPT_STEP_ABOVE, above) - frame.sweep.xy) / (frame.sweep.z * cells);
  float2 inside = smoothstep(0.0, 0.04, min(place, 1.0 - place));
  found.part = frame.sweep.w * inside.x * inside.y * (1.0 - smoothstep(1.9, 3.2, p.world.y));
  if (found.part <= 0.0) {
    return found;
  }
  place = clamp(place, 1.0 / cells, 1.0 - 1.0 / cells);
  float4 sum = swept_texture.SampleLevel(float2(place.x * 0.5, place.y), 0.0);
  float4 ways = swept_texture.SampleLevel(float2(place.x * 0.5 + 0.5, place.y), 0.0);
  float bright = luma(sum.rgb);
  float turn = max(bright + 1.5708 * dot(ways.xy, p.normal.xz), 0.0) / max(bright, 1e-5);
  found.light = sum.rgb * turn;
  found.light /= 1.0 + luma(found.light) / SWEPT_LIMIT;
  found.light *= found.part;
  float sky = saturate(sum.a + 1.5708 * dot(ways.zw, p.normal.xz));
  found.sky = lerp(1.0, sky, found.part * frame.sweep_powers.y);
  return found;
}

#endif

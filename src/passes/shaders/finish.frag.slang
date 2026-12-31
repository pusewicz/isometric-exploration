#include "mist.slang"
#include "palette.slang"

static const float FIRE_COVERED = 0.1;
static const float2 GHOST_COVERED = float2(0.015, 0.07);
static const float GHOST_DITHER = 0.32;

float4 resolve(int2 native, int id) {
  int count = samples();
  float4 sum = 0.0;
  float weight = 0.0;
  for (int y = 0; y < count; y++) {
    for (int x = 0; x < count; x++) {
      int2 at = native * count + int2(x, y);
      float4 material = material_at(at);
      int kind = int(material.z * 255.0 + 0.5);
      bool fire = (kind == FLAME || kind == EMBER) && depth_at(at) < FAR_DEPTH * 0.5;
      float part = int(material.x * 255.0 + 0.5) == id ? 1.0 : look(13);
      part = fire ? 0.0 : part;
      float4 lit = color_texture.SampleLevel(uv_of(at), 0.0);
      sum += saturate(float4(lit.rgb, lit.a - 1.0)) * part;
      weight += part;
    }
  }
  return sum / max(weight, 0.001);
}

float tone_at(int2 native) {
  int2 at = native * samples() + samples() / 2;
  return sqrt(luma(max(color_texture.SampleLevel(uv_of(limit(at)), 0.0).rgb, 0.0)));
}

float slow_gradient(int2 native, float through) {
  float here = tone_at(native);
  float change = max(abs(tone_at(native + int2(2, 0)) - here), abs(tone_at(native + int2(0, 2)) - here));
  return 1.0 - smoothstep(0.03, 0.09, change * through);
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  int2 native = int2(position.xy);
  int2 middle = native * samples() + samples() / 2;
  float4 material = material_at(middle);
  int kind = int(material.z * 255.0 + 0.5);
  bool empty = depth_at(middle) >= FAR_DEPTH * 0.5;
  bool fire = !empty && (kind == FLAME || kind == EMBER);
  float4 lit = color_texture.SampleLevel(uv_of(middle), 0.0);
  float3 flame = fire ? palette_color(int(albedo_texture.SampleLevel(uv_of(middle), 0.0).r * 255.0 + 0.5)) : 0.0;
  if (fire && lit.a < FIRE_COVERED) {
    return float4(flame, 1.0);
  }
  int id = int(material.x * 255.0 + 0.5);
  int2 cell = native + int2(frame.grid.xy);
  float4 resolved = fire ? float4(lit.rgb + flame * flame * (1.0 - lit.a), saturate(lit.a - 1.0)) : max(resolve(native, id), 0.0);
  float3 color = resolved.rgb;
  float through = 1.0;
  float ghostly = resolved.a;
  if (!empty && frame.mist.x > 0.0) {
    Mist mist = mist_along(world_at(middle, depth_at(middle)), bayer4(cell));
    float ghost = ghostly * GHOST_CLEAR;
    color = lerp(color * mist.through + mist.light, color, ghost);
    through = lerp(mist.through, 1.0, ghost);
  }
  color = sqrt(color);
  color = lerp(luma(color).xxx, color, look(3));
  color = max((color - 0.3) * look(2) + 0.3, 0.0) * look(4);
  color += (hash2(float2(cell)) - 0.5) * look(5);
  if (has(DITHER)) {
    color += (bayer4(cell) - 0.5) * look(6) * slow_gradient(native, through);
  }
  float pattern = bayer4(cell);
  color = saturate(color + (pattern - 0.5) * GHOST_DITHER * ghostly * (1.0 - ghostly));
  bool haunted = ghostly > lerp(GHOST_COVERED.x, GHOST_COVERED.y, pattern);
  return float4(haunted ? palette_nearest_ghost(color) : palette_nearest(color), 1.0);
}

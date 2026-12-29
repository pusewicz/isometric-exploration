#include "mist.slang"

float3 palette_color(int index) {
  uint word = frame.palette[index / 4][index % 4];
  return float3(float(word & 255u), float((word >> 8) & 255u), float((word >> 16) & 255u)) / 255.0;
}

float3 palette_nearest(float3 color) {
  int count = int(frame.counts.z);
  int first = int(frame.counts.w);
  if (count <= first) {
    return color;
  }
  float best = 1e9;
  float3 result = color;
  for (int i = first; i < count; i++) {
    float3 candidate = palette_color(i);
    float3 offset = candidate - color;
    float score = dot(offset * offset, float3(2.0, 4.0, 2.6));
    if (score < best) {
      best = score;
      result = candidate;
    }
  }
  return result;
}

float3 resolve(int2 native, int id) {
  int count = samples();
  float3 sum = 0.0;
  float weight = 0.0;
  for (int y = 0; y < count; y++) {
    for (int x = 0; x < count; x++) {
      int2 at = native * count + int2(x, y);
      float same = id_at(at) == id ? 1.0 : 0.0;
      sum += color_texture.SampleLevel(uv_of(at), 0.0).rgb * same;
      weight += same;
    }
  }
  return sum / max(weight, 1.0);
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
  if (!empty && (kind == FLAME || kind == EMBER)) {
    float4 slot = albedo_texture.SampleLevel(uv_of(middle), 0.0);
    return float4(palette_color(int(slot.r * 255.0 + 0.5)), 1.0);
  }
  int id = int(material.x * 255.0 + 0.5);
  int2 cell = native + int2(frame.grid.xy);
  float3 color = max(resolve(native, id), 0.0);
  float through = 1.0;
  if (!empty && frame.mist.x > 0.0) {
    Mist mist = mist_along(world_at(middle, depth_at(middle)), bayer4(cell));
    color = color * mist.through + mist.light;
    through = mist.through;
  }
  color = sqrt(color);
  color = lerp(luma(color).xxx, color, look(3));
  color = max((color - 0.3) * look(2) + 0.3, 0.0) * look(4);
  color += (hash2(float2(cell)) - 0.5) * look(5);
  if (has(DITHER)) {
    color += (bayer4(cell) - 0.5) * look(6) * slow_gradient(native, through);
  }
  return float4(palette_nearest(saturate(color)), 1.0);
}

#include "material.slang"
#include "water.slang"

static const int SEARCH_TAPS = 4;
static const int SHADE_TAPS = 6;
static const float SEARCH_REACH = 0.08;
static const float SUN_WIDTH = 0.022;
static const float SHADOW_LEAN = 0.006;

float2 tap_place(int index, int count, float turn) {
  float angle = (float(index) + turn) * 2.399963;
  return float2(cos(angle), sin(angle)) * sqrt((float(index) + 0.5) / float(count));
}

float sun_visibility(Pixel p) {
  if (!has(SHADOWS)) {
    return 1.0;
  }
  float texel = frame.sun_color.w;
  float3 moved = p.world + p.normal * texel * 2.5 + frame.sun.xyz * texel * 2.0;
  float4 clip = mul(frame.sun_projection, float4(moved, 1.0));
  float2 place = clip.xy * float2(0.5, -0.5) + 0.5;
  if (any(place < 0.0) || any(place > 1.0)) {
    return 1.0;
  }
  float size = 1.0 / (texel * frame.output.w);
  float turn = pattern_at(p.at) * 16.0;
  float lean = SHADOW_LEAN;
  float blocked = 0.0;
  float gap = 0.0;
  for (int i = 0; i < SEARCH_TAPS; i++) {
    float2 offset = tap_place(i, SEARCH_TAPS, turn);
    float before = clip.z - shadow_texture.SampleLevel(place + offset * SEARCH_REACH * size, 0.0);
    if (before > SEARCH_REACH * lean) {
      blocked += 1.0;
      gap += before;
    }
  }
  float far = gap / max(blocked, 1.0) * frame.occlusion.z;
  float reach = clamp(far * SUN_WIDTH, texel * 0.7, SEARCH_REACH);
  float open = 0.0;
  for (int i = 0; i < SHADE_TAPS; i++) {
    float2 offset = tap_place(i, SHADE_TAPS, turn);
    float before = clip.z - shadow_texture.SampleLevel(place + offset * reach * size, 0.0);
    open += before > reach * lean ? 0.0 : 1.0;
  }
  return open / float(SHADE_TAPS);
}

float occlusion_here(int2 at) {
  if (!has(OCCLUSION)) {
    return 1.0;
  }
  float center = depth_at(at);
  float sum = 0.0;
  float weight = 0.0;
  for (int y = -2; y < 2; y++) {
    for (int x = -2; x < 2; x++) {
      int2 q = limit(at + int2(x, y));
      float near = abs(depth_at(q) - center) < 0.4 ? 1.0 : 0.02;
      sum += occlusion_texture.SampleLevel(uv_of(q), 0.0) * near;
      weight += near;
    }
  }
  return pow(sum / weight, frame.occlusion.y);
}

float lamp_visibility(Pixel p, float3 lamp) {
  float3 start = p.world + p.normal * 0.06;
  float3 path = lamp - start;
  static const int STEPS = 20;
  float jitter = pattern_at(p.at);
  for (int i = 0; i < STEPS; i++) {
    float t = (float(i) + 0.2 + 0.7 * jitter) / float(STEPS);
    float3 q = screen_of(start + path * t * 0.92);
    if (any(q.xy < 0.0) || any(q.xy > 1.0)) {
      return 1.0;
    }
    float behind = q.z - depth_at(int2(q.xy * frame.size.xy));
    if (behind > 0.07 && behind < 1.1) {
      return 0.0;
    }
  }
  return 1.0;
}

float3 lamp_light(Pixel p, Wet wet, float4 position_radius, float4 color_shadow, inout float3 mirrored) {
  float3 offset = position_radius.xyz - p.world;
  float distance = length(offset);
  float reach = saturate(1.0 - distance / position_radius.w);
  if (reach <= 0.0) {
    return 0.0;
  }
  float facing = saturate(dot(p.normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
  float amount = reach * reach * facing;
  if (amount > 0.004 && color_shadow.w > 0.5 && has(SHADOWS)) {
    amount *= lamp_visibility(p, position_radius.xyz);
  }
  if (wet.film > 0.0) {
    mirrored += color_shadow.rgb * wet_mirror(p, wet, offset / max(distance, 0.001)) * amount / max(facing, 0.05);
  }
  return color_shadow.rgb * amount;
}

float3 figure_light(Pixel p, float lit) {
  float toward = saturate(-dot(p.normal, normalize(view_direction(p.world))));
  float rim = pow(1.0 - toward, 3.0) * saturate(p.normal.y + 0.6);
  return lerp(luma(frame.ambient_up.rgb), frame.ambient_up.rgb, 0.4) * (1.0 - lit) * (0.45 + 0.55 * toward + 1.6 * rim) * look(9);
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  Pixel p = pixel_at(int2(position.xy));
  if (p.empty) {
    return float4(frame.outside.rgb * frame.outside.rgb, 1.0);
  }
  if (is_mirror() && (p.kind == FLAME || p.kind == EMBER)) {
    float3 fire = palette_color(int(p.albedo.r * 255.0 + 0.5));
    return float4(fire * fire, 1.0);
  }
  if (p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    return float4(p.albedo * p.albedo, 1.0);
  }
  float hidden = is_mirror() ? 1.0 : occlusion_here(p.at);
  Material m = material_of(p, hidden);
  Wet wet = wet_at(p);
  m.albedo = wet_color(m.albedo, wet.soaked);
  m.rough = lerp(m.rough, 0.3, wet.film);
  if (p.kind == WATER) {
    wet.normal = water_normal(p.world.xz);
  }
  float3 toward = -normalize(view_direction(p.world));
  float facing = dot(p.normal, frame.sun.xyz);
  float visible = facing > 0.0 ? sun_visibility(p) : 0.0;
  float cloud = cloud_light(p.world);
  float3 sun_color = frame.sun_color.rgb * cloud;
  float3 bounce = bounce_light() * cloud;
  float3 light = lerp(frame.ambient_down.rgb + bounce, frame.ambient_up.rgb, p.normal.y * 0.5 + 0.5);
  light *= hidden * lerp(1.0 - look(0), 1.0, visible);
  float direct = saturate(facing) * visible * lerp(1.0, hidden, 0.45);
  light += sun_color * direct;
  if (p.kind == FIGURE) {
    light += figure_light(p, saturate(facing) * visible);
  }
  float3 mirrored = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    light += lamp_light(p, wet, frame.lights[i].position_radius, frame.lights[i].color_shadow, mirrored) * lerp(1.0, hidden, 0.7);
  }
  float3 color = m.albedo * light;
  if (p.kind == WATER) {
    color = water_color(color, p.at, p.world, p.depth, p.id, wet.normal);
    float3 middle = normalize(frame.sun.xyz + toward);
    color += sun_color * pow(saturate(dot(wet.normal, middle)), WATER_GLINT) * p.shine * 2.0 * visible * look(1);
  } else {
    color += sky_mirror(m, wet.normal, toward, bounce) * hidden * lerp(1.0 - look(0), 1.0, visible) * look(1);
    color += sun_mirror(m, wet.normal, toward) * sun_color * visible * look(1);
    color += m.mirror * (light - sun_color * direct) * metal_of(p) * 0.5;
  }
  if (wet.film > 0.0) {
    color += mirrored + wet_sky(p, wet, hidden);
  }
  color = lerp(color, p.albedo * p.albedo * 2.0, p.glow);
  if (frame.outside.w > 0.0) {
    float far = smoothstep(14.0, 52.0, length(p.world - frame.eye.xyz)) * frame.outside.w;
    color = lerp(color, frame.outside.rgb * frame.outside.rgb, far);
  }
  return float4(color, 1.0);
}

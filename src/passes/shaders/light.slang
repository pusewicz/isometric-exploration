#ifndef LIGHT_SLANG
#define LIGHT_SLANG

#include "material.slang"
#include "water.slang"
#include "swept.slang"

static const float FAINT_LAMP = 0.02;

#ifdef RAY_STAGE
#include "rays_light.slang"
#else
static const int SEARCH_TAPS = 4;
static const int SHADE_TAPS = 6;
static const float SEARCH_REACH = 0.08;
static const float SUN_WIDTH = 0.022;
static const float CLOUD_REACH = 0.6;
static const float CLOUD_WIDTH = 0.4;
static const float CLOUDED = 0.5;
static const float SHADOW_LEAN = 0.006;
static const float WEAK_LAMP = 0.05;

float2 tap_place(int index, int count, float turn) {
  float angle = (float(index) + turn) * 2.399963;
  return float2(cos(angle), sin(angle)) * sqrt((float(index) + 0.5) / float(count));
}

float sun_part(Pixel p, float pattern, float shade) {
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
  float turn = pattern * 16.0;
  float widest = lerp(SEARCH_REACH, CLOUD_REACH, shade);
  float lean = SHADOW_LEAN;
  float blocked = 0.0;
  float gap = 0.0;
  for (int i = 0; i < SEARCH_TAPS; i++) {
    float2 offset = tap_place(i, SEARCH_TAPS, turn);
    float before = clip.z - shadow_texture.SampleLevel(place + offset * widest * size, 0.0);
    if (before > widest * lean) {
      blocked += 1.0;
      gap += before;
    }
  }
  if (blocked == 0.0 && shade > CLOUDED) {
    return 1.0;
  }
  float far = gap / max(blocked, 1.0) * frame.occlusion.z;
  float reach = clamp(far * lerp(SUN_WIDTH, CLOUD_WIDTH, shade), texel * 0.7, widest);
  float open = 0.0;
  for (int i = 0; i < SHADE_TAPS; i++) {
    float2 offset = tap_place(i, SHADE_TAPS, turn);
    float before = clip.z - shadow_texture.SampleLevel(place + offset * reach * size, 0.0);
    open += before > reach * lean ? 0.0 : 1.0;
  }
  return open / float(SHADE_TAPS);
}

float pattern_in(int2 at, int index) {
  return bayer4((native_of(at) + int2(frame.grid.xy)) * 2 + int2(index & 1, index >> 1));
}

float sun_visibility(Pixel p, float shade) {
  if (!p.whole) {
    return sun_part(p, pattern_at(p.at), shade);
  }
  float first = sun_part(p, pattern_in(p.at, 0), shade);
  float second = sun_part(p, pattern_in(p.at, 2), shade);
  if (first == second && (first == 0.0 || first == 1.0)) {
    return first;
  }
  if (shade > CLOUDED) {
    return (first + second) * 0.5;
  }
  return (first + second + sun_part(p, pattern_in(p.at, 1), shade) + sun_part(p, pattern_in(p.at, 3), shade)) * 0.25;
}

float lamp_shadow(Pixel p, float3 lamp, float amount) {
  float3 start = p.world + p.normal * 0.06;
  if (!p.whole) {
    return lamp_visibility(start, lamp, pattern_at(p.at));
  }
  float first = lamp_visibility(start, lamp, pattern_in(p.at, 0));
  float second = lamp_visibility(start, lamp, pattern_in(p.at, 2));
  if (first == second && amount < WEAK_LAMP) {
    return first;
  }
  return (first + second + lamp_visibility(start, lamp, pattern_in(p.at, 1)) + lamp_visibility(start, lamp, pattern_in(p.at, 3))) * 0.25;
}
#endif

float occlusion_here(Pixel p) {
  if (!has(OCCLUSION)) {
    return 1.0;
  }
  float2 step = frame.size.zw * float(samples());
  float2 middle = float2(native_of(p.at));
  float sum = 0.0;
  float weight = 0.0;
  for (int y = 0; y <= 1; y++) {
    for (int x = 0; x <= 1; x++) {
      float2 corner = (middle + float2(float(x), float(y))) * step;
      float4 near = select(abs(occlusion_texture.GatherGreen(corner) - p.depth) < 0.4, float4(1.0), float4(0.02));
      sum += dot(occlusion_texture.GatherRed(corner), near);
      weight += dot(near, float4(1.0));
    }
  }
  return pow(sum / weight, frame.occlusion.y);
}

float3 lamp_light(Pixel p, Wet wet, float4 position_radius, float4 color_shadow, float swept, inout float3 mirrored) {
  float3 offset = position_radius.xyz - p.world;
  float distance = length(offset);
  float reach = saturate(1.0 - distance / position_radius.w);
  if (reach <= 0.0) {
    return 0.0;
  }
  float facing = saturate(dot(p.normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
  float amount = reach * reach * facing;
  if (amount > FAINT_LAMP && color_shadow.w > 0.5 && has(SHADOWS)) {
#ifdef RAY_STAGE
    amount *= lamp_shadow(p, float4(position_radius.xyz, lamp_room(color_shadow.w)), amount);
#else
    amount *= lamp_shadow(p, position_radius.xyz, amount);
#endif
  }
  if (color_shadow.w < 0.5) {
    amount *= 1.0 - swept;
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

float4 light_with(Pixel p, float hidden) {
  if (p.empty) {
    return float4(frame.outside.rgb * frame.outside.rgb, 1.0);
  }
  bool fire = p.kind == FLAME || p.kind == EMBER;
  if (is_mirror() && fire) {
    float3 color = palette_color(int(p.albedo.r * 255.0 + 0.5));
    return float4(color * color, 1.0);
  }
  if (p.kind == UNLIT || fire) {
    return float4(p.albedo * p.albedo, fire ? 0.0 : 1.0);
  }
  Material m = material_of(p, hidden);
  Wet wet = wet_at(p);
  m.albedo = wet_color(m.albedo, wet.soaked);
  m.rough = lerp(m.rough, 0.3, wet.film);
  if (p.kind == WATER) {
    wet.normal = water_normal(p.world.xz);
  }
  float3 toward = -normalize(view_direction(p.world));
  float facing = dot(p.normal, frame.sun.xyz);
  float shade = cloud_shade(p.world);
  float visible = facing > 0.0 ? sun_visibility(p, shade) : 0.0;
  float cloud = lerp(1.0, frame.clouds.y, shade);
  float3 sun_color = frame.sun_color.rgb * cloud;
  Swept swept = swept_at(p);
  float3 bounce = bounce_light() * cloud * (1.0 - swept.part);
  float3 light = lerp(frame.ambient_down.rgb + bounce, frame.ambient_up.rgb, p.normal.y * 0.5 + 0.5);
  light *= hidden * lerp(1.0 - look(0), 1.0, visible) * swept.sky;
  light += swept.light * lerp(1.0, hidden, 0.7);
  float direct = saturate(facing) * visible * lerp(1.0, hidden, 0.45);
  light += sun_color * direct;
  if (p.kind == FIGURE) {
    light += figure_light(p, saturate(facing) * visible);
  }
  float3 mirrored = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    light += lamp_light(p, wet, frame.lights[i].position_radius, frame.lights[i].color_shadow, swept.part, mirrored) * lerp(1.0, hidden, 0.7);
  }
  float3 color = m.albedo * light;
  if (p.kind == WATER) {
    color = water_color(color, p.at, p.world, p.depth, p.id, wet.normal);
    float3 middle = normalize(frame.sun.xyz + toward);
    color += sun_color * pow(saturate(dot(wet.normal, middle)), WATER_GLINT) * p.shine * 2.0 * visible * look(1);
  } else {
#ifdef RAY_STAGE
    color += mirror_over(m, p, wet.normal, toward, bounce, hidden * lerp(1.0 - look(0), 1.0, visible)) * look(1);
#else
    color += sky_mirror(m, wet.normal, toward, bounce) * hidden * lerp(1.0 - look(0), 1.0, visible) * look(1);
#endif
    color += sun_mirror(m, wet.normal, toward) * sun_color * visible * look(1);
    color += m.mirror * (light - sun_color * direct) * metal_of(p) * 0.5;
  }
  if (wet.film > 0.0) {
#ifdef RAY_STAGE
    color = wet_over(color, p, wet, hidden) + mirrored;
#else
    color += mirrored + wet_sky(p, wet, hidden);
#endif
  }
  color = lerp(color, p.albedo * p.albedo * 2.0, p.glow);
  return float4(hazed(color, p.world), 1.0);
}

float4 light_of(Pixel p) {
  bool shaded = !p.empty && !is_mirror() && p.kind != UNLIT && p.kind != FLAME && p.kind != EMBER;
  return light_with(p, shaded ? occlusion_here(p) : 1.0);
}

#endif

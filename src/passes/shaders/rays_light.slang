#ifndef RAYS_LIGHT_SLANG
#define RAYS_LIGHT_SLANG

#include "rays.slang"
#include "material.slang"

static const int SOFT_RAYS = 16;
static const int MAP_TAPS = 8;
static const float MAP_REACH = 0.14;
static const float MAP_LEAN = 0.006;
static const float CLOUD_REACH = 0.6;
static const float LEAF_AWAY = 0.4;
static const float SUN_SPREAD = 0.022;
static const float CLOUD_SPREAD = 0.16;
static const float LAMP_SIZE = 0.16;
static const float MIRROR_FAR = 16.0;
static const float MIRROR_FADE = 7.0;
static const float BRIGHTEST_MIRRORED = 1.6;
static const float PUDDLE_MIRROR = 0.45;
static const float LEAST_LAMP = 0.02;
static const float REFLECTED_LEVEL = 2.0;
static const float STEADY_FILM = 0.55;
static const float3 GROUND_TONE = float3(0.40, 0.34, 0.29);

float3 ray_start(Pixel p) {
  return p.world + p.normal * START_AWAY;
}

float lamp_room(float shadow) {
  return shadow - 1.0;
}

float3 shadow_start(Pixel p, float3 way) {
  return ray_start(p) + way * (p.kind == CUTOUT ? LEAF_AWAY : 0.0);
}

float pattern_in(int2 at, int index) {
  return bayer4((native_of(at) + int2(frame.grid.xy)) * 2 + int2(index & 1, index >> 1));
}

float sun_part(Pixel p, float pattern, float shade, int index) {
  float spread = lerp(SUN_SPREAD, CLOUD_SPREAD, shade) * frame.rays.x;
  float3 way = normalize(aimed(frame.sun.xyz, disc_place(pattern, index, SOFT_RAYS / 4) * spread));
  return is_blocked(shadow_start(p, way), way, SUN_FAR, CASTS) ? 0.0 : 1.0;
}

float sun_in_map(Pixel p, float pattern, float shade) {
  float texel = frame.sun_color.w;
  float3 moved = p.world + p.normal * texel * 2.5 + frame.sun.xyz * texel * 2.0;
  float4 clip = mul(frame.sun_projection, float4(moved, 1.0));
  float2 place = clip.xy * float2(0.5, -0.5) + 0.5;
  if (any(place < 0.0) || any(place > 1.0)) {
    return 1.0;
  }
  float widest = lerp(MAP_REACH, CLOUD_REACH, shade);
  float size = 1.0 / (texel * frame.output.w);
  float open = 0.0;
  for (int i = 0; i < MAP_TAPS; i++) {
    float2 offset = disc_place(pattern, i, MAP_TAPS) * widest * size;
    float before = clip.z - shadow_texture.SampleLevel(place + offset, 0.0);
    open += before > widest * MAP_LEAN ? 0.0 : 1.0;
  }
  return open / float(MAP_TAPS);
}

float sun_visibility(Pixel p, float shade) {
  if (!has(SHADOWS)) {
    return 1.0;
  }
  float pattern = pattern_at(p.at);
  float known = sun_in_map(p, pattern, shade);
  if (known == 0.0 || known == 1.0) {
    return known;
  }
  if (!p.whole) {
    return sun_part(p, pattern, shade, 0);
  }
  float sum = 0.0;
  for (int i = 0; i < SOFT_RAYS; i++) {
    sum += sun_part(p, pattern_in(p.at, i & 3), shade, i >> 2);
  }
  return sum / float(SOFT_RAYS);
}

float lamp_part(Pixel p, float4 lamp, float pattern, int index) {
  float3 way = normalize(lamp.xyz - p.world);
  float3 start = shadow_start(p, way);
  float3 target = lamp.xyz + aimed(way, disc_place(pattern, index, SOFT_RAYS / 4) * LAMP_SIZE * frame.rays.x) - way;
  float3 path = target - start;
  float distance = length(path);
  return is_blocked(start, path / distance, max(distance - lamp.w, 0.0), CASTS) ? 0.0 : 1.0;
}

float lamp_shadow(Pixel p, float4 lamp, float amount) {
  if (!p.whole) {
    return lamp_part(p, lamp, pattern_at(p.at), 0);
  }
  float sum = lamp_part(p, lamp, pattern_in(p.at, 0), 0) + lamp_part(p, lamp, pattern_in(p.at, 3), 3);
  if (sum != 1.0 || amount < LEAST_LAMP * 2.0) {
    return sum * 0.5;
  }
  sum = 0.0;
  for (int i = 0; i < SOFT_RAYS; i++) {
    sum += lamp_part(p, lamp, pattern_in(p.at, i & 3), i >> 2);
  }
  return sum / float(SOFT_RAYS);
}

float3 lamps_at(float3 world, float3 normal) {
  float3 sum = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    float3 path = frame.lights[i].position_radius.xyz - world;
    float distance = max(length(path), 0.001);
    float reach = saturate(1.0 - distance / frame.lights[i].position_radius.w);
    float amount = reach * reach * saturate(dot(normal, path / distance) * 0.8 + 0.2);
    sum += frame.lights[i].color_shadow.rgb * amount;
  }
  return sum;
}

float3 light_from(Hit hit, float3 from, float3 way) {
  uint2 paint = paint_of(hit.corner);
  float4 look_bytes = bytes_of(paint.x);
  float4 kind = bytes_of(paint.y);
  int number = int(kind.y);
  if (number == FLAME) {
    float shade = saturate((flame_heat(hit.thing, hit.corner.uv) - 0.10) / 0.86) * 9.0;
    float3 color = palette_color(10 + int(shade));
    return color * color;
  }
  if (number == EMBER) {
    float3 color = palette_color(3);
    return color * color;
  }
  float3 world = from + way * hit.distance;
  float3 albedo = min(look_bytes.rgb * tone_of(hit.corner.tone) / 255.0, 1.0) * hit.thing.tint.rgb;
  if (number == GROUND) {
    albedo = GROUND_TONE;
  } else if (kind.x < NO_LAYER) {
    albedo *= tiles.SampleLevel(float3(hit.corner.uv, kind.x), REFLECTED_LEVEL).rgb;
  }
  float glow = saturate(max(float((hit.corner.surface >> 8) & 255u), kind.z) / 255.0 + hit.thing.tint.a - 1.0);
  Pixel q;
  q.at = int2(0);
  q.albedo = albedo;
  q.normal = normal_of(hit, way);
  q.world = world;
  q.depth = 0.0;
  q.glow = glow;
  q.shine = 0.0;
  q.height = 0.0;
  q.id = 0;
  q.kind = number;
  q.empty = false;
  q.whole = false;
  float facing = saturate(dot(q.normal, frame.sun.xyz));
  if (facing > 0.0 && has(SHADOWS)) {
    facing *= sun_tap(world + q.normal * frame.sun_color.w * 2.5, float3(0.0));
  }
  Swept swept = swept_at(q);
  float cloud = cloud_light(world);
  float3 light = lerp(frame.ambient_down.rgb + bounce_light() * cloud * (1.0 - swept.part), frame.ambient_up.rgb, q.normal.y * 0.5 + 0.5);
  light = light * swept.sky + swept.light + frame.sun_color.rgb * cloud * facing + lamps_at(world, q.normal);
  return lerp(albedo * albedo * light, albedo * albedo * 2.0, glow);
}

float3 wet_over(float3 color, Pixel p, Wet wet, float hidden) {
  float3 base = color + wet_sky(p, wet, hidden);
  float film = smoothstep(0.2, 0.9, wet.film) * frame.rays.y;
  if (film < 0.05) {
    return base;
  }
  float3 view = normalize(view_direction(p.world));
  float3 up = float3(0.0, 1.0, 0.0);
  float3 normal = normalize(lerp(wet.normal, up, p.kind == GROUND ? smoothstep(0.25, STEADY_FILM, wet.film) * 0.93 : 0.0));
  float3 away = reflect(view, normal);
  away.y = max(away.y, 0.02);
  away = normalize(away);
  float3 from = ray_start(p);
  Hit hit = hit_along(from, away, MIRROR_FAR, SHOWS);
  if (!hit.found) {
    return base;
  }
  float edge = pow(1.0 - saturate(-dot(normal, view)), 5.0);
  float close = 1.0 - smoothstep(MIRROR_FAR * 0.5, MIRROR_FAR, hit.distance);
  float amount = saturate(film * lerp(PUDDLE_MIRROR, 1.0, edge)) * close;
  return lerp(base, min(light_from(hit, from, away), float3(BRIGHTEST_MIRRORED)), amount);
}

float3 mirror_over(Material m, Pixel p, float3 normal, float3 toward, float3 bounce, float dim) {
  float3 sky = sky_mirror(m, normal, toward, bounce) * dim;
  float part = metal_of(p) * (1.0 - smoothstep(0.45, 0.72, m.rough)) * frame.rays.z;
  if (part < 0.05) {
    return sky;
  }
  float3 away = reflect(-toward, normal);
  if (dot(away, p.normal) < 0.02) {
    return sky;
  }
  float3 from = ray_start(p);
  Hit hit = hit_along(from, away, MIRROR_FADE, SHOWS);
  if (!hit.found) {
    return sky;
  }
  float close = 1.0 - hit.distance / MIRROR_FADE;
  float graze = pow(1.0 - saturate(dot(normal, toward)), 5.0) * (1.0 - m.rough);
  float3 seen = min(light_from(hit, from, away), float3(BRIGHTEST_MIRRORED));
  return lerp(sky, seen * lerp(m.mirror, float3(1.0), graze * 0.6), min(part, 1.0) * close * close);
}

#endif

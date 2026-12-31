#ifndef RAYS_LIGHT_SLANG
#define RAYS_LIGHT_SLANG

#include "rays.slang"
#include "material.slang"

static const int SUN_RAYS = 2;
static const float SUN_SPREAD = 0.022;
static const float CLOUD_SPREAD = 0.16;
static const float LAMP_SIZE = 0.16;
static const float LAMP_ROOM = 0.35;
static const float MIRROR_FAR = 40.0;
static const float LEAST_LAMP = 0.02;
static const float REFLECTED_LEVEL = 2.0;
static const float STEADY_FILM = 0.55;
static const float3 GROUND_TONE = float3(0.40, 0.34, 0.29);

float3 ray_start(Pixel p) {
  return p.world + p.normal * START_AWAY;
}

float pattern_in(int2 at, int index) {
  return bayer4((native_of(at) + int2(frame.grid.xy)) * 2 + int2(index & 1, index >> 1));
}

float sun_part(Pixel p, float pattern, float shade, int count) {
  float spread = lerp(SUN_SPREAD, CLOUD_SPREAD, shade) * frame.rays.y;
  float open = 0.0;
  for (int i = 0; i < count; i++) {
    float3 way = normalize(aimed(frame.sun.xyz, disc_place(pattern, i, count) * spread));
    open += is_blocked(ray_start(p), way, SUN_FAR, CASTS) ? 0.0 : 1.0;
  }
  return open / float(count);
}

float sun_visibility(Pixel p, float shade) {
  if (!has(SHADOWS)) {
    return 1.0;
  }
  if (!p.whole) {
    return sun_part(p, pattern_at(p.at), shade, 1);
  }
  float first = sun_part(p, pattern_in(p.at, 0), shade, SUN_RAYS) + sun_part(p, pattern_in(p.at, 3), shade, SUN_RAYS);
  if (first == 0.0 || first == 2.0) {
    return first * 0.5;
  }
  return (first + sun_part(p, pattern_in(p.at, 1), shade, SUN_RAYS) + sun_part(p, pattern_in(p.at, 2), shade, SUN_RAYS)) * 0.25;
}

float lamp_part(Pixel p, float3 lamp, float pattern) {
  float3 start = ray_start(p);
  float3 way = normalize(lamp - start);
  float3 target = lamp + (aimed(way, disc_place(pattern, 0, 1) * LAMP_SIZE * frame.rays.y) - way);
  float3 path = target - start;
  float distance = length(path);
  return is_blocked(start, path / distance, max(distance - LAMP_ROOM, 0.0), CASTS) ? 0.0 : 1.0;
}

float lamp_shadow(Pixel p, float3 lamp, float amount) {
  if (!p.whole) {
    return lamp_part(p, lamp, pattern_at(p.at));
  }
  float first = lamp_part(p, lamp, pattern_in(p.at, 0)) + lamp_part(p, lamp, pattern_in(p.at, 3));
  if (first != 1.0 && amount < LEAST_LAMP * 2.0) {
    return first * 0.5;
  }
  return (first + lamp_part(p, lamp, pattern_in(p.at, 1)) + lamp_part(p, lamp, pattern_in(p.at, 2))) * 0.25;
}

float3 sky_along(float3 way) {
  float3 above = frame.ambient_up.rgb * (1.5 + 0.9 * saturate(1.0 - way.y)) + frame.sun_color.rgb * 0.12;
  return lerp(frame.ambient_down.rgb, above, smoothstep(-0.2, 0.2, way.y));
}

float3 lamps_at(float3 world, float3 normal) {
  float3 sum = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    float3 path = frame.lights[i].position_radius.xyz - world;
    float distance = max(length(path), 0.001);
    float reach = saturate(1.0 - distance / frame.lights[i].position_radius.w);
    float amount = reach * reach * saturate(dot(normal, path / distance) * 0.8 + 0.2);
    if (amount > LEAST_LAMP * 2.0 && frame.lights[i].color_shadow.w > 0.5
        && is_blocked(world + normal * START_AWAY, path / distance, max(distance - LAMP_ROOM, 0.0), CASTS)) {
      amount = 0.0;
    }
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
  if (facing > 0.0 && has(SHADOWS) && is_blocked(ray_start(q), frame.sun.xyz, SUN_FAR, CASTS)) {
    facing = 0.0;
  }
  Swept swept = swept_at(q);
  float cloud = cloud_light(world);
  float3 light = lerp(frame.ambient_down.rgb + bounce_light() * cloud * (1.0 - swept.part), frame.ambient_up.rgb, q.normal.y * 0.5 + 0.5);
  light = light * swept.sky + swept.light + frame.sun_color.rgb * cloud * facing + lamps_at(world, q.normal);
  return lerp(albedo * albedo * light, albedo * albedo * 2.0, glow);
}

float3 light_along(Pixel p, float3 way) {
  float3 from = ray_start(p);
  Hit hit = hit_along(from, way, MIRROR_FAR, SHOWS);
  return hit.found ? light_from(hit, from, way) : sky_along(way);
}

float3 wet_over(float3 color, Pixel p, Wet wet, float hidden) {
  float film = smoothstep(0.2, 0.85, wet.film) * wet.film;
  if (film * frame.rays.z < 0.01) {
    return color + wet_sky(p, wet, hidden);
  }
  float3 view = normalize(view_direction(p.world));
  float3 normal = normalize(lerp(wet.normal, float3(0.0, 1.0, 0.0), p.kind == GROUND ? smoothstep(0.25, STEADY_FILM, wet.film) * 0.93 : 0.0));
  float edge = pow(1.0 - saturate(-dot(normal, view)), 5.0);
  float amount = saturate(film * lerp(0.36, 1.0, edge) * frame.rays.z);
  float3 away = reflect(view, normal);
  away.y = max(away.y, 0.02);
  return lerp(color, light_along(p, normalize(away)), amount);
}

float3 mirror_over(Material m, Pixel p, float3 normal, float3 toward, float3 bounce) {
  float3 sky = sky_mirror(m, normal, toward, bounce);
  float part = metal_of(p) * (1.0 - smoothstep(0.45, 0.72, m.rough)) * frame.rays.w;
  if (part < 0.05) {
    return sky;
  }
  float3 away = reflect(-toward, normal);
  float spread = m.rough * m.rough * 0.8;
  float3 sum = 0.0;
  int count = p.whole ? 2 : 1;
  for (int i = 0; i < count; i++) {
    float pattern = p.whole ? pattern_in(p.at, i * 3) : pattern_at(p.at);
    float3 way = normalize(aimed(away, disc_place(pattern, 0, 1) * spread));
    if (dot(way, p.normal) < 0.02) {
      way = away;
    }
    sum += light_along(p, way);
  }
  float graze = pow(1.0 - saturate(dot(normal, toward)), 5.0) * (1.0 - m.rough);
  return lerp(sky, sum / float(count) * lerp(m.mirror, float3(1.0), graze * 0.6), min(part, 1.0));
}

#endif

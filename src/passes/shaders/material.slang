#ifndef MATERIAL_SLANG
#define MATERIAL_SLANG

#include "wet.slang"

static const float3 DUST_TONE = float3(0.27, 0.215, 0.17);
static const float3 BARE_PAINTED = float3(0.36, 0.35, 0.33);
static const float3 BARE_METAL = float3(0.44, 0.46, 0.49);
static const float3 GRIME_TONE = float3(0.045, 0.034, 0.028);
static const float3 MUD_TONE = float3(0.135, 0.098, 0.074);
static const float MUD_HEIGHT = 0.75;
static const float HEM_HEIGHT = 0.6;
static const float LIQUID_SHINE = 0.8;
static const float FIGURE_METAL = 0.4;
static const float GROUND_BOUNCE = 0.17;

struct Material {
  float3 albedo;
  float3 mirror;
  float rough;
}

float metal_of(Pixel p) {
  if (p.kind == METAL) {
    return 1.0;
  }
  return p.kind == FIGURE ? smoothstep(FIGURE_METAL, FIGURE_METAL + 0.1, p.shine) : 0.0;
}

float edge_turn(Pixel p, int2 along, float3 axis) {
  float turn = 0.0;
  for (int side = -1; side <= 1; side += 2) {
    int2 q = limit(p.at + along * side);
    if (id_at(q) != p.id || abs(depth_at(q) - p.depth) > 0.35) {
      continue;
    }
    float3 other = normal_texture.SampleLevel(uv_of(q), 0.0).xyz;
    turn += dot(other - p.normal, axis) * float(side);
  }
  return turn;
}

float worn_edge(Pixel p) {
  int reach = max(samples() / 2, 1);
  float turn = edge_turn(p, int2(reach, 0), normalize(frame.axis_x.xyz))
             - edge_turn(p, int2(0, reach), normalize(frame.axis_y.xyz));
  return turn > 0.0 ? smoothstep(0.35, 1.1, turn) : -smoothstep(0.55, 1.3, -turn);
}

struct Dirt {
  float grime;
  float mud;
}

Dirt dirt_of(Pixel p, float hidden, bool fixed) {
  Dirt dirt;
  dirt.grime = 0.0;
  dirt.mud = 0.0;
  float corner = smoothstep(0.9, 0.35, hidden);
  if (p.kind == GROUND) {
    float stain = noise2(p.world.xz * 0.6 + 130.0) * 0.6 + noise2(p.world.xz * 2.1 + 60.0) * 0.26 + noise2(p.world.xz * 6.3 + 20.0) * 0.14;
    dirt.grime = max(corner * 0.55, smoothstep(0.59, 0.67, stain) * 0.34);
  } else if (p.kind == FIGURE) {
    dirt.grime = corner * 0.3;
    dirt.mud = smoothstep(HEM_HEIGHT, 0.0, p.world.y) * 0.6;
  } else if (fixed) {
    float side = 1.0 - smoothstep(0.35, 0.75, abs(p.normal.y));
    float patch = noise3(p.world * 1.7 + 150.0) * 0.75 + noise3(p.world * 6.7 + 15.0) * 0.25;
    float run = noise3(p.world * float3(6.5, 0.55, 6.5) + 110.0);
    float streak = smoothstep(0.48, 0.70, run) * side * smoothstep(0.25, 0.5, patch);
    dirt.grime = saturate(corner * 0.7 + streak * 0.72 + smoothstep(0.53, 0.68, patch) * 0.42);
    float splash = MUD_HEIGHT * (0.6 + 0.9 * noise3(p.world * float3(3.1, 0.0, 3.1) + 30.0));
    dirt.mud = smoothstep(splash, splash * 0.15, p.world.y) * side * 0.75;
  }
  dirt.grime = saturate(dirt.grime * look(14));
  dirt.mud = saturate(dirt.mud * look(14));
  return dirt;
}

Material material_of(Pixel p, float hidden) {
  Material m;
  m.albedo = p.albedo * p.albedo;
  float metal = metal_of(p);
  bool fixed = (p.kind == SOLID && p.shine < LIQUID_SHINE) || p.kind == PAINT || p.kind == METAL;
  if (fixed || p.kind == FIGURE) {
    float edge = worn_edge(p);
    if (edge < 0.0) {
      m.albedo *= 1.0 + edge * 0.45;
    } else if (p.kind == PAINT || p.kind == METAL) {
      float chips = smoothstep(0.34, 0.60, noise3(p.world * 13.0 + 40.0));
      m.albedo = lerp(m.albedo, p.kind == PAINT ? BARE_PAINTED : BARE_METAL, saturate(edge * chips * look(8)));
    } else {
      m.albedo *= 1.0 + edge * look(8) * 0.6;
    }
  }
  if (fixed) {
    float blotches = saturate((noise3(p.world * 2.6 + 90.0) * 0.65 + noise3(p.world * 6.1 + 20.0) * 0.35 - 0.3) * 2.2);
    m.albedo *= lerp(0.74, 1.06, blotches);
    float up = saturate(p.normal.y * 1.25 - 0.25);
    float settled = up * (0.35 + 0.65 * noise3(p.world * 8.0 + 70.0)) * look(12);
    m.albedo = lerp(m.albedo, DUST_TONE, saturate(settled * (p.kind == METAL ? 0.45 : 1.0)));
  }
  Dirt dirt = dirt_of(p, hidden, fixed);
  m.albedo = lerp(m.albedo, MUD_TONE, dirt.mud);
  m.albedo = lerp(m.albedo, GRIME_TONE, dirt.grime);
  float clean = (1.0 - dirt.mud) * (1.0 - dirt.grime);
  metal *= clean;
  m.rough = lerp(0.72, 0.26, p.shine * clean);
  m.mirror = lerp(float3(0.04), m.albedo * 1.5 + 0.04, metal);
  m.albedo *= 1.0 - 0.72 * metal;
  return m;
}

float3 sun_mirror(Material m, float3 normal, float3 toward) {
  float3 sun = frame.sun.xyz;
  float3 middle = normalize(sun + toward);
  float across = saturate(dot(normal, sun));
  float around = saturate(dot(normal, middle));
  float power = m.rough * m.rough;
  float square = power * power;
  float spread = around * around * (square - 1.0) + 1.0;
  float shape = square / (3.14159 * spread * spread);
  float reach = 0.25 / lerp(1.0, saturate(dot(toward, middle)), 0.8);
  return m.mirror * min(shape * reach, 6.0) * across;
}

float3 bounce_light() {
  return frame.sun_color.rgb * saturate(frame.sun.y) * GROUND_BOUNCE;
}

float3 sky_mirror(Material m, float3 normal, float3 toward, float3 bounce) {
  float3 away = reflect(-toward, normal);
  float3 above = frame.ambient_up.rgb * (1.5 + 0.9 * saturate(1.0 - away.y)) + frame.sun_color.rgb * 0.10;
  float3 below = frame.ambient_down.rgb * 0.7 + bounce;
  float3 around = lerp(below, above, smoothstep(-0.45, 0.45, away.y));
  float graze = pow(1.0 - saturate(dot(normal, toward)), 5.0) * (1.0 - m.rough);
  return around * lerp(m.mirror, float3(1.0), graze * 0.6);
}

#endif

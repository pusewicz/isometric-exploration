#include "surface.slang"
#include "fire_data.slang"
#include "tracks.slang"

#ifndef VERTEX_STAGE

static const float NO_LAYER = 254.5;
static const float CLAY = 0.0;
static const float DUST = 1.0;
static const float SALT = 2.0;
static const float GRAVEL = 3.0;
static const float GROUND_SCALE = 1.0 / 9.0;
static const float WET_DEPTH = 0.09;
static const float WET_SHADE = 0.58;
static const float PRINT_DEPTH = 0.26;
static const float PRINT_SHADE = 0.44;
static const float RIM_HEIGHT = 0.10;
static const float RIM_LIGHT = 0.10;
static const float3 DEEP_WATER = float3(0.12, 0.20, 0.20);

float3 bumped(float3 normal, float3 world, float height, float amount);

void ground_surface(inout Surface s, Fragment_Input input) {
  float2 at = input.world.xz;
  float2 uv = at * GROUND_SCALE;
  float2 other = float2(uv.y * 0.83 + uv.x * 0.41, uv.x * 0.83 - uv.y * 0.41) + 0.37;
  float swap = smoothstep(0.46, 0.54, noise2(at * 0.21) + (noise2(at * 2.3) - 0.5) * 0.3);
  float4 clay = lerp(tile(uv, CLAY), tile(other, CLAY), swap);
  float4 dust = lerp(tile(uv, DUST), tile(other, DUST), swap);
  float4 salt = tile(other * 1.1, SALT);
  float4 gravel = lerp(tile(uv * 1.13, GRAVEL), tile(other * 1.13, GRAVEL), swap);
  float3 mask = input.color.rgb;
  float ragged = (noise2(at * 1.7) - 0.5) * 0.35 + (noise2(at * 5.1) - 0.5) * 0.25;
  float3 weight = saturate((mask - 0.5 + ragged * float3(0.8, 1.0, 1.0)) * 3.2 + 0.5);
  float4 mixed = lerp(clay, dust, weight.r);
  mixed = lerp(mixed, gravel, saturate(weight.b * 1.6 - (1.0 - gravel.a) * 0.6));
  mixed = lerp(mixed, salt, saturate(weight.g * 1.5 - (1.0 - salt.a) * 0.7));
  float4 fine = tile(at * 0.47 + 0.13, SALT);
  float detail = (fine.a - 0.5) * lerp(0.14, 0.4, weight.g);
  mixed.rgb *= 1.0 + detail;
  mixed.a += detail * 0.25;
  float soft = lerp(0.6, 1.0, weight.r) * lerp(1.0, 0.75, weight.g) * lerp(1.0, 0.4, weight.b);
  Track track = track_at(at);
  mixed.a += (track.rim * RIM_HEIGHT - track.depth * PRINT_DEPTH) * soft;
  mixed.rgb *= 1.0 + (track.rim * RIM_LIGHT - track.depth * PRINT_SHADE) * soft;
  float broad = fbm2(at * 0.16 + 9.0) - 0.5;
  float wet = smoothstep(0.0, WET_DEPTH, -input.world.y);
  s.albedo = mixed.rgb * (1.0 + broad * 0.16) * input.tint.rgb * lerp(1.0, WET_SHADE, wet);
  s.normal = bumped(s.normal, input.world, mixed.a, look(7) * 0.22);
  s.shine = 0.0;
  s.height = saturate(mixed.a);
  s.kind = GROUND;
}

void water_surface(inout Surface s, Fragment_Input input) {
  float depth = smoothstep(0.0, 0.55, input.color.r);
  float3 bed = tile(input.world.xz * GROUND_SCALE, CLAY).rgb * WET_SHADE;
  s.albedo = lerp(bed, DEEP_WATER, 0.25 + 0.75 * depth);
}

[[vk::binding(TEXTURE_SLOT(1), 2)]]
Sampler2D<float4> fire_texture;

static const float FLAME_FIRST = 10.0;
static const float FLAME_SHADES = 10.0;

void flash_surface(inout Surface s, Fragment_Input input, float age, float pattern) {
  float2 p = input.uv * 2.0 - 1.0;
  float away = length(p);
  float spike = noise2(p / max(away, 0.001) * 2.4 + input.params.y * 37.0 + 20.0);
  float heat = saturate(1.0 - away / (0.30 + 0.75 * spike)) * (1.0 - 0.6 * age);
  s.alpha = heat > 0.06 + 0.12 * pattern ? 1.0 : 0.0;
  float shade = saturate(heat * 2.2) * (FLAME_SHADES - 1.0) + pattern;
  s.albedo = float3((FLAME_FIRST + min(floor(shade), FLAME_SHADES - 1.0)) / 255.0, 0.0, 0.0);
}

void smoke_surface(inout Surface s, Fragment_Input input, float age, float pattern) {
  float2 p = input.uv * 2.0 - 1.0;
  float lump = fbm2(p * 1.5 + input.params.y * 31.0 + 20.0 + float2(0.0, age * 0.8));
  float edge = 1.0 - length(p) - (lump - 0.35) * 0.9;
  float density = saturate(edge * 2.8) * saturate((1.0 - age) * 1.7);
  s.alpha = density > 0.04 + 0.9 * pattern ? 1.0 : 0.0;
  float3 right = normalize(frame.axis_x.xyz);
  float3 toward = -normalize(view_direction(input.world));
  float3 up = normalize(cross(toward, right));
  float2 round = p + (lump - 0.5) * 0.8;
  s.normal = normalize(right * round.x - up * round.y + toward * sqrt(max(1.0 - dot(round, round), 0.1)));
  s.albedo = float3(0.64, 0.62, 0.60) * input.tint.rgb;
  s.shine = 0.0;
  s.kind = CUTOUT;
}

void flame_surface(inout Surface s, Fragment_Input input) {
  int2 cell = int2(floor(input.clip.xy / frame.grid.z)) + int2(frame.grid.xy);
  float pattern = bayer4(cell);
  if (input.params.z >= 2.0) {
    smoke_surface(s, input, input.params.z - 2.0, pattern);
    return;
  }
  if (input.params.z >= 1.0) {
    flash_surface(s, input, input.params.z - 1.0, pattern);
    return;
  }
  float2 place = clamp(input.uv * FIRE_CELL, 0.5, FIRE_CELL - 0.5);
  float2 cell_of_frame = float2(fmod(input.params.y, FIRE_GRID.x), floor(input.params.y / FIRE_GRID.x));
  float heat = fire_texture.SampleLevel((cell_of_frame + place / FIRE_CELL) / FIRE_GRID, 0.0).r;
  s.alpha = heat > 0.10 + 0.16 * pattern ? 1.0 : 0.0;
  float shade = saturate((heat - 0.10) / 0.86) * (FLAME_SHADES - 1.0) + pattern;
  s.albedo = float3((FLAME_FIRST + min(floor(shade), FLAME_SHADES - 1.0)) / 255.0, 0.0, 0.0);
}

void ember_surface(inout Surface s, Fragment_Input input) {
  float spots = noise2(input.world.xz * 11.0 + input.world.y * 7.0);
  float slot = floor(noise2(input.world.xz * 6.0 + 31.0 + input.world.y * 5.0) * 5.0);
  if (spots < 0.36) {
    s.albedo = float3(0.10, 0.07, 0.06);
    s.kind = SOLID;
    return;
  }
  s.albedo = float3((spots > 0.6 ? slot : 5.0 + slot) / 255.0, 0.0, 0.0);
}

void scene_surface(inout Surface s, Fragment_Input input) {
  if (s.kind == GROUND) {
    ground_surface(s, input);
    return;
  }
  if (s.kind == WATER) {
    water_surface(s, input);
    return;
  }
  if (s.kind == FLAME) {
    flame_surface(s, input);
    return;
  }
  if (s.kind == EMBER) {
    ember_surface(s, input);
    return;
  }
  if (input.surface.x < NO_LAYER) {
    float4 texel = tile(input.uv, floor(input.surface.x + 0.5));
    s.albedo *= texel.rgb;
    if (s.kind == CUTOUT) {
      s.alpha = texel.a;
    } else {
      s.normal = bumped(s.normal, input.world, texel.a, look(7) * 0.10);
    }
  }
}
#endif

#include "surface.slang"

#ifndef VERTEX_STAGE

static const float NO_LAYER = 254.5;
static const float CLAY = 0.0;
static const float DUST = 1.0;
static const float SALT = 2.0;
static const float GRAVEL = 3.0;
static const float GROUND_SCALE = 1.0 / 9.0;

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
  float broad = fbm2(at * 0.16 + 9.0) - 0.5;
  s.albedo = mixed.rgb * (1.0 + broad * 0.16) * input.tint.rgb;
  s.normal = bumped(s.normal, input.world, mixed.a, look(7) * 0.22);
  s.shine = 0.0;
  s.kind = GROUND;
}

void flame_surface(inout Surface s, Fragment_Input input) {
  float2 at = float2(input.uv.x * 2.0 - 1.0, 1.0 - input.uv.y);
  float step = floor(time() * 10.0) + input.params.y * 91.0;
  float strength = input.params.z;
  float bend = (noise2(float2(at.y * 2.2 - step * 0.33, step * 0.17)) - 0.5) * at.y * 1.1;
  float ragged = noise2(float2(at.x * 3.4 + 7.0, at.y * 3.0 - step * 0.62)) * 0.62
               + noise2(float2(at.x * 7.0, at.y * 6.0 - step * 1.1)) * 0.38;
  float width = 0.78 * pow(saturate(1.0 - at.y * 0.92), 0.65) * saturate(at.y * 5.0 + 0.55);
  float inside = 1.0 - abs(at.x + bend) / max(width, 0.001);
  float heat = inside * 0.9 + (ragged - 0.5) * 1.5 - at.y * (1.35 - 0.55 * strength) + 0.28;
  s.alpha = heat > 0.06 ? 1.0 : 0.0;
  int level = heat > 1.08 ? 4 : (heat > 0.76 ? 3 : (heat > 0.45 ? 2 : (heat > 0.22 ? 1 : 0)));
  s.albedo = float3(float(10 + level) / 255.0, 0.0, 0.0);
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

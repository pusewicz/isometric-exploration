#include "blood.slang"

static const float RUN = 1.0;
static const float POOL = 2.0;
static const float LEAST_FACING = 0.3;
static const float STEEPEST_RUN = 0.45;
static const float SOFT_EDGE = 0.12;
static const float3 FRESH_LOSS = float3(0.85, 4.4, 4.6);
static const float3 DRY_LOSS = float3(1.35, 3.3, 3.5);
static const float FRESH_RED = 0.115;
static const float DRY_RED = 0.06;
static const float DARKEST_SURFACE = 0.01;
static const float MOST_GAIN = 1.25;
static const float GRADIENT_STEP = 0.05;
static const float RELIEF = 0.55;
static const float GLOSS = 1.3;
static const float GLOSS_SIZE = 26.0;

bool takes_blood(Pixel p, Blood_Input input) {
  bool faces = dot(p.normal, normalize(input.up)) > LEAST_FACING;
  bool stands = input.kind < RUN - 0.5 || input.kind > RUN + 0.5 || abs(p.normal.y) < STEEPEST_RUN;
  return faces && stands && !p.empty && p.kind != UNLIT && p.kind != FLAME && p.kind != EMBER && p.kind != WATER && p.kind != FIGURE && p.kind != LAMP_GLASS;
}

float drop_depth(float2 q, float seed) {
  float away = length(q);
  float2 way = q / max(away, 0.001);
  float ray = noise2(way * 2.2 + seed * 91.0);
  float lump = noise2(q * 2.2 + seed * 57.0) - 0.5;
  float body = 0.46 + 0.46 * ray * ray + lump * 0.3 - away;
  float speck = (noise2(q * 3.6 + seed * 33.0) - 0.74) * 1.8 * saturate((1.0 - away) * 5.0);
  return max(body, speck);
}

float run_depth(float2 q, float ran, float seed) {
  float2 top = float2((q.x + 0.55) * 2.4, q.y);
  float body = drop_depth(top, seed);
  float column = noise2(float2(q.y * 5.0 + seed * 71.0, seed * 13.0));
  float end = -0.5 + 1.45 * column * ran;
  float drip = min((column - 0.52) * 1.3, (end - q.x) * 1.5) * step(-0.6, q.x);
  return max(body, min(drip, (0.8 - abs(q.y)) * 2.0));
}

float pool_depth(float2 q, float seed) {
  return 0.82 - length(q) + (fbm2(q * 2.3 + seed * 57.0) - 0.5) * 0.75;
}

float depth_of(float2 q, Blood_Input input) {
  float seed = input.life.w;
  float worn = (1.0 - input.life.x) * 0.8;
  if (input.kind > POOL - 0.5) {
    return pool_depth(q, seed) - worn;
  }
  if (input.kind > RUN - 0.5) {
    return run_depth(q, input.life.z, seed) - worn;
  }
  return drop_depth(q, seed) - worn;
}

[shader("fragment")]
float4 fragment_main(Blood_Input input) : SV_Target0 {
  Pixel p = pixel_at(int2(input.clip.xy));
  float3 offset = p.world - input.place;
  float2 q = float2(dot(offset, input.along), dot(offset, input.across));
  if (!takes_blood(p, input) || abs(dot(offset, input.up)) > 1.0 || dot(q, q) > 1.0) {
    discard;
  }
  float depth = depth_of(q, input);
  float cover = saturate(depth / SOFT_EDGE);
  if (cover <= 0.0) {
    discard;
  }
  float fresh = saturate(input.life.y);
  float thick = saturate(depth * 2.0);
  float3 through = exp(-lerp(DRY_LOSS, FRESH_LOSS, fresh) * (0.6 + 0.8 * thick));
  float surface = max(p.albedo.r * p.albedo.r, DARKEST_SURFACE);
  through.r = max(through.r, min(lerp(DRY_RED, FRESH_RED, fresh) / surface, MOST_GAIN));
  float2 slope = float2(saturate(depth_of(q + float2(GRADIENT_STEP, 0.0), input) * 2.0), saturate(depth_of(q + float2(0.0, GRADIENT_STEP), input) * 2.0)) - thick;
  slope *= RELIEF / (2.0 * GRADIENT_STEP);
  float3 normal = normalize(p.normal - normalize(input.along) * slope.x - normalize(input.across) * slope.y);
  float3 halfway = normalize(frame.sun.xyz - normalize(view_direction(p.world)));
  float gloss = pow(saturate(dot(normal, halfway)), GLOSS_SIZE) * GLOSS * input.life.y * saturate(depth * 3.0);
  return float4(lerp(float3(1.0), through, cover) + gloss, 1.0);
}

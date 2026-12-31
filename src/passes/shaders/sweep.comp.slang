#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2D<float4> matter;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2DArray<float4> sides;

static const int WAYS = 6;
static const float SLOPES[WAYS] = {0.013382, 0.115529, 0.299569, 0.538972, 0.792872, 0.97359};
static const float SHARES[WAYS] = {0.066987, 0.183013, 0.25, 0.25, 0.183013, 0.066987};
static const float BLUR = 0.07;

groupshared uint2 front[CELLS * WAYS];

uint2 packed(float4 light) {
  uint4 bits = f32tof16(light);
  return uint2(bits.x | (bits.y << 16), bits.z | (bits.w << 16));
}

float4 front_at(int row, int way) {
  if (row < 0 || row >= CELLS) {
    return float4(0.0, 0.0, 0.0, 1.0);
  }
  uint2 bits = front[row * WAYS + way];
  return f16tof32(uint4(bits.x & 0xffffu, bits.x >> 16, bits.y & 0xffffu, bits.y >> 16));
}

[shader("compute")]
[numthreads(256, 1, 1)]
void compute_main(uint3 local : SV_GroupThreadID, uint3 group : SV_GroupID) {
  int row = int(local.x);
  int side = int(group.z);
  bool reverse = side >= 4;
  bool turned = (side & 3) >= 2;
  int shift = SHIFTS[side];
  float haze = frame.sweep_powers.w;
  uint2 outside = packed(float4(0.0, 0.0, 0.0, 1.0));
  for (int way = 0; way < WAYS; way++) {
    front[row * WAYS + way] = outside;
  }
  for (int column = 0; column < CELLS; column++) {
    GroupMemoryBarrierWithGroupSync();
    float4 coming[WAYS];
    float4 seen = 0.0;
    for (int way = 0; way < WAYS; way++) {
      float4 straight = front_at(row, way);
      float4 slanted = front_at(row + shift, way);
      coming[way] = lerp(straight, slanted, SLOPES[way]);
      seen += (straight + slanted) * 0.5 * SHARES[way];
    }
    int along = reverse ? CELLS - 1 - column : column;
    int2 cell = turned ? int2(row, along) : int2(along, row);
    sides.Store(uint3(uint2(cell), uint(side)), seen);
    float4 here = matter.Load(int3(cell, 0));
    bool open = here.a >= 2.0;
    float through = open ? here.a - 2.0 : here.a;
    float4 added = float4(here.rgb, open ? through * haze / (1.0 - haze) : 0.0);
    GroupMemoryBarrierWithGroupSync();
    for (int way = 0; way < WAYS; way++) {
      int before = max(way - 1, 0);
      int after = min(way + 1, WAYS - 1);
      float left = 0.125 * (SHARES[way] + SHARES[before]) * float(WAYS);
      float right = 0.125 * (SHARES[way] + SHARES[after]) * float(WAYS);
      float4 mixed = coming[way] + BLUR * (left * (coming[before] - coming[way]) + right * (coming[after] - coming[way]));
      front[row * WAYS + way] = packed(added + through * mixed);
    }
  }
}

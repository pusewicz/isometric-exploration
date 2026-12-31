#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2D<float4> matter;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2DArray<float4> beams;

static const float4 OUTSIDE = float4(0.0, 0.0, 0.0, 1.0);

groupshared float4 front[2][PAIR][CELLS];

float4 front_at(int turn, int way, int row) {
  return row < 0 || row >= CELLS ? OUTSIDE : front[turn][way][row];
}

[shader("compute")]
[numthreads(256, 1, 1)]
void compute_main(uint3 local : SV_GroupThreadID, uint3 group : SV_GroupID) {
  int row = int(local.x);
  int beam = int(group.z);
  int side = beam * PAIR / WAYS;
  int first = beam * PAIR % WAYS;
  bool reverse = side >= 4;
  bool turned = (side & 3) >= 2;
  int shift = SHIFTS[side];
  float haze = frame.sweep_powers.w;
  float sky = haze / (1.0 - haze);
  for (int way = 0; way < PAIR; way++) {
    front[0][way][row] = OUTSIDE;
  }
  for (int column = 0; column < CELLS; column++) {
    int along = reverse ? CELLS - 1 - column : column;
    int2 cell = turned ? int2(row, along) : int2(along, row);
    float4 here = matter.Load(int3(cell, 0));
    GroupMemoryBarrierWithGroupSync();
    int turn = column & 1;
    bool open = here.a >= 2.0;
    float through = open ? here.a - 2.0 : here.a;
    float4 added = float4(here.rgb, open ? through * sky : 0.0);
    float4 sum = 0.0;
    for (int way = 0; way < PAIR; way++) {
      float4 straight = front_at(turn, way, row);
      float4 slanted = front_at(turn, way, row + shift);
      sum += (straight + slanted) * 0.5 * SHARES[first + way];
      front[1 - turn][way][row] = added + through * lerp(straight, slanted, SLOPES[first + way]);
    }
    beams.Store(uint3(uint2(cell), uint(beam)), sum);
  }
}

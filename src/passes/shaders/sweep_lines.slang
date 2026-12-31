#include "plan.slang"

[[vk::binding(0, 2)]]
Texture2D<float4> matter;
[[vk::binding(1, 2)]]
[format("rgba16f")]
WTexture2DArray<float4> beams;

static const int LINES = CELLS / GRAIN;
static const float4 OUTSIDE = float4(0.0, 0.0, 0.0, 1.0);

groupshared float4 front[2][LINES];

float4 front_at(int turn, int row) {
  return row < 0 || row >= LINES ? OUTSIDE : front[turn][row];
}

int2 cell_at(int along, int row, bool turned) {
  return turned ? int2(row, along) : int2(along, row);
}

[shader("compute")]
[numthreads(LINES, 1, 1)]
void compute_main(uint3 local : SV_GroupThreadID, uint3 group : SV_GroupID) {
  int row = int(local.x);
  int beam = int(group.z);
  int side = beam / WAYS;
  float slope = SLOPES[beam % WAYS];
  float share = SHARES[beam % WAYS];
  bool reverse = side >= 4;
  bool turned = (side & 3) >= 2;
  int shift = SHIFTS[side];
  float haze = frame.sweep_powers.w;
  float sky = haze / (1.0 - haze);
  front[0][row] = OUTSIDE;
  for (int column = 0; column < LINES; column++) {
    float4 added = 0.0;
    float through = 0.0;
    for (int line = 0; line < GRAIN; line++) {
      float4 line_added = 0.0;
      float line_through = 1.0;
      for (int step = 0; step < GRAIN; step++) {
        int along = column * GRAIN + step;
        along = reverse ? CELLS - 1 - along : along;
        float4 here = matter.Load(int3(cell_at(along, row * GRAIN + line, turned), 0));
        bool open = here.a >= 2.0;
        float passed = open ? here.a - 2.0 : here.a;
        line_added = float4(here.rgb, open ? passed * sky : 0.0) + passed * line_added;
        line_through *= passed;
      }
      added += line_added / float(GRAIN);
      through += line_through / float(GRAIN);
    }
    GroupMemoryBarrierWithGroupSync();
    int turn = column & 1;
    float4 straight = front_at(turn, row);
    float4 slanted = front_at(turn, row + shift);
    int2 cell = cell_at(reverse ? LINES - 1 - column : column, row, turned);
    beams.Store(uint3(uint2(cell), uint(beam)), (straight + slanted) * 0.5 * share);
    front[1 - turn][row] = added + through * lerp(straight, slanted, slope);
  }
}

#ifndef FIGURE_SLANG
#define FIGURE_SLANG

static const uint FIGURE_BONES = 20u;
static const uint BONE_ROWS = 3u;
static const float SHARE_WHOLE = 62.0;

struct Figure_Bones {
  uint first;
  uint second;
  float share;
}

Figure_Bones figure_bones(uint low, uint high) {
  Figure_Bones bones;
  bones.first = low & 31u;
  bones.second = low >> 5 | (high & 3u) << 3;
  bones.share = float(high >> 2) / SHARE_WHOLE;
  return bones;
}

float4 pose_row(uint pose, uint column, uint start);

float4 figure_row(Figure_Bones bones, uint pose, uint start, uint row) {
  return lerp(pose_row(pose, bones.first * BONE_ROWS + row, start), pose_row(pose, bones.second * BONE_ROWS + row, start), bones.share);
}

#endif

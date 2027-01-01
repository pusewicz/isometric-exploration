#define RAY_STAGE
#include "rays.slang"
#include "cloth.slang"
#include "figure.slang"

[[vk::binding(44, 2)]]
RWStructuredBuffer<float> output;

float4 pose_row(uint pose, uint column, uint start) {
  uint at = (start + pose * FIGURE_BONES * BONE_ROWS + column) * VERTEX_BYTES;
  return float4(asfloat(vertices.Load3(at)), asfloat(vertices.Load(at + 16)));
}

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  Thing thing = things[id.y];
  if (id.x >= thing.shape.w) {
    return;
  }
  uint at = (thing.shape.y + id.x) * VERTEX_BYTES;
  float4 local = float4(asfloat(vertices.Load3(at)), 1.0);
  uint poses = uint(thing.params.w + 0.5);
  if (poses > 0) {
    Figure_Bones bones = figure_bones(vertices.Load(at + 28) >> 24, vertices.Load(at + 12) >> 24);
    uint pose = uint(thing.params.y + 0.5);
    float3 moved;
    for (uint row = 0; row < BONE_ROWS; row++) {
      moved[row] = dot(figure_row(bones, pose, poses, row), local);
    }
    local.xyz = float3(moved.x, max(moved.y, 0.0), moved.z);
  }
  float3 world = float3(dot(thing.row_x, local), dot(thing.row_y, local), dot(thing.row_z, local));
  float bend = float((vertices.Load(at + 28) >> 16) & 255u) / 255.0;
  world.xz += bend_offset(world.xz, bend, thing.params.y);
  if (thing.params.z >= CLOTH_CUSTOM) {
    Cloth_Place cloth = cloth_place(thing.params.z, local.xz);
    float3 slope_x, slope_y;
    world += cloth_offset(cloth.index, cloth.place, slope_x, slope_y);
  }
  uint first = (thing.shape.z + id.x) * 3;
  output[first] = world.x;
  output[first + 1] = world.y;
  output[first + 2] = world.z;
}

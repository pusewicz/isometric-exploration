#define RAY_STAGE
#include "rays.slang"
#include "cloth.slang"

[[vk::binding(44, 2)]]
RWStructuredBuffer<float> output;

[shader("compute")]
[numthreads(8, 8, 1)]
void compute_main(uint3 id : SV_DispatchThreadID) {
  Thing thing = things[id.y];
  if (id.x >= thing.shape.w) {
    return;
  }
  uint at = (thing.shape.y + id.x) * VERTEX_BYTES;
  float4 local = float4(asfloat(vertices.Load3(at)), 1.0);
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

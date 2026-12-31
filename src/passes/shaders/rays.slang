#ifndef RAYS_SLANG
#define RAYS_SLANG

#include "lamps.slang"
#include "paint.slang"

struct Thing {
  float4 row_x;
  float4 row_y;
  float4 row_z;
  float4 params;
  uint4 shape;
}

[[vk::binding(40, 2)]]
RaytracingAccelerationStructure scene;
[[vk::binding(41, 2)]]
StructuredBuffer<Thing> things;
[[vk::binding(42, 2)]]
ByteAddressBuffer vertices;
[[vk::binding(43, 2)]]
StructuredBuffer<uint> indices;
[[vk::binding(TEXTURE_SLOT(11), 2)]]
Sampler2DArray<float4> tiles;

static const uint VERTEX_BYTES = 32u;
static const float NO_LAYER = 254.5;

uint paint_of(uint surface) {
  uint number = surface & 255u;
  uint4 pair = frame.materials[number / 2];
  return (number & 1) == 0 ? pair.y : pair.w;
}

bool stops(uint number, uint primitive, float2 across) {
  Thing thing = things[number];
  float3 weight = float3(1.0 - across.x - across.y, across.x, across.y);
  float2 uv = 0.0;
  uint surface = 0;
  for (uint i = 0; i < 3; i++) {
    uint at = (indices[thing.shape.x + primitive * 3 + i] + thing.shape.y) * VERTEX_BYTES;
    uv += asfloat(vertices.Load2(at + 16)) * weight[i];
    surface = vertices.Load(at + 28);
  }
  float4 kind = bytes_of(paint_of(surface));
  return int(kind.y) != CUTOUT || kind.x >= NO_LAYER || tiles.SampleLevel(float3(uv, kind.x), 0.0).a >= 0.5;
}

bool is_blocked(float3 from, float3 way, float reach) {
  RayDesc ray;
  ray.Origin = from;
  ray.Direction = way;
  ray.TMin = 0.0;
  ray.TMax = reach;
  RayQuery<RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
  query.TraceRayInline(scene, RAY_FLAG_NONE, 1u, ray);
  while (query.Proceed()) {
    if (query.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE
        && stops(query.CandidateInstanceID(), query.CandidatePrimitiveIndex(), query.CandidateTriangleBarycentrics())) {
      query.CommitNonOpaqueTriangleHit();
    }
  }
  return query.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
}

#endif

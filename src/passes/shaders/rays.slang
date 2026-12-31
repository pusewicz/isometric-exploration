#ifndef RAYS_SLANG
#define RAYS_SLANG

#include "swept.slang"
#include "paint.slang"
#include "fire_data.slang"

struct Thing {
  float4 row_x;
  float4 row_y;
  float4 row_z;
  float4 tint;
  float4 params;
  uint4 shape;
}

struct Corner {
  float3 normal;
  float2 uv;
  uint tone;
  uint surface;
}

struct Hit {
  bool found;
  float distance;
  Thing thing;
  Corner corner;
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
[[vk::binding(TEXTURE_SLOT(12), 2)]]
Sampler2D<float4> fire_texture;

static const uint CASTS = 1u;
static const uint SHOWS = 2u;
static const uint HIDES = 4u;

static const uint VERTEX_BYTES = 32u;
static const float NO_LAYER = 254.5;
static const float ANY_LAYER_LEVEL = 0.0;
static const float START_AWAY = 0.03;
static const float SUN_FAR = 90.0;

float3 normal_from(uint bits) {
  int3 parts = int3(int(bits << 24) >> 24, int(bits << 16) >> 24, int(bits << 8) >> 24);
  return max(float3(parts) / 127.0, float3(-1.0));
}

Corner corner_at(Thing thing, uint primitive, float2 across) {
  float3 weight = float3(1.0 - across.x - across.y, across.x, across.y);
  Corner found;
  found.normal = 0.0;
  found.uv = 0.0;
  found.tone = 0;
  found.surface = 0;
  for (uint i = 0; i < 3; i++) {
    uint at = (indices[thing.shape.x + primitive * 3 + i] + thing.shape.y) * VERTEX_BYTES;
    found.normal += normal_from(vertices.Load(at + 12)) * weight[i];
    found.uv += asfloat(vertices.Load2(at + 16)) * weight[i];
    if (i == 0) {
      found.tone = vertices.Load(at + 24);
      found.surface = vertices.Load(at + 28);
    }
  }
  return found;
}

uint2 paint_of(Corner corner) {
  uint number = corner.surface & 255u;
  uint4 pair = frame.materials[number / 2];
  return (number & 1) == 0 ? pair.xy : pair.zw;
}

float flame_heat(Thing thing, float2 uv) {
  if (thing.params.z >= 1.0) {
    return 0.0;
  }
  float2 place = clamp(uv * FIRE_CELL, 0.5, FIRE_CELL - 0.5);
  float2 cell = float2(fmod(thing.params.y, FIRE_GRID.x), floor(thing.params.y / FIRE_GRID.x));
  return fire_texture.SampleLevel((cell + place / FIRE_CELL) / FIRE_GRID, 0.0).r;
}

bool stops(uint number, uint primitive, float2 across) {
  Thing thing = things[number];
  Corner corner = corner_at(thing, primitive, across);
  float4 kind = bytes_of(paint_of(corner).y);
  if (int(kind.y) == CUTOUT) {
    return kind.x >= NO_LAYER || tiles.SampleLevel(float3(corner.uv, kind.x), ANY_LAYER_LEVEL).a >= 0.5;
  }
  return int(kind.y) != FLAME || flame_heat(thing, corner.uv) > 0.18;
}

bool is_blocked(float3 from, float3 way, float reach, uint mask) {
  RayDesc ray;
  ray.Origin = from;
  ray.Direction = way;
  ray.TMin = 0.0;
  ray.TMax = reach;
  RayQuery<RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH> query;
  query.TraceRayInline(scene, RAY_FLAG_NONE, mask, ray);
  while (query.Proceed()) {
    if (query.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE
        && stops(query.CandidateInstanceID(), query.CandidatePrimitiveIndex(), query.CandidateTriangleBarycentrics())) {
      query.CommitNonOpaqueTriangleHit();
    }
  }
  return query.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
}

float distance_along(float3 from, float3 way, float reach, uint mask) {
  RayDesc ray;
  ray.Origin = from;
  ray.Direction = way;
  ray.TMin = 0.0;
  ray.TMax = reach;
  RayQuery<RAY_FLAG_NONE> query;
  query.TraceRayInline(scene, RAY_FLAG_NONE, mask, ray);
  while (query.Proceed()) {
    if (query.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE
        && stops(query.CandidateInstanceID(), query.CandidatePrimitiveIndex(), query.CandidateTriangleBarycentrics())) {
      query.CommitNonOpaqueTriangleHit();
    }
  }
  return query.CommittedStatus() == COMMITTED_TRIANGLE_HIT ? query.CommittedRayT() : reach;
}

Hit hit_along(float3 from, float3 way, float reach, uint mask) {
  RayDesc ray;
  ray.Origin = from;
  ray.Direction = way;
  ray.TMin = 0.0;
  ray.TMax = reach;
  RayQuery<RAY_FLAG_NONE> query;
  query.TraceRayInline(scene, RAY_FLAG_NONE, mask, ray);
  while (query.Proceed()) {
    if (query.CandidateType() == CANDIDATE_NON_OPAQUE_TRIANGLE
        && stops(query.CandidateInstanceID(), query.CandidatePrimitiveIndex(), query.CandidateTriangleBarycentrics())) {
      query.CommitNonOpaqueTriangleHit();
    }
  }
  Hit hit;
  hit.found = query.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
  if (hit.found) {
    hit.distance = query.CommittedRayT();
    hit.thing = things[query.CommittedInstanceID()];
    hit.corner = corner_at(hit.thing, query.CommittedPrimitiveIndex(), query.CommittedTriangleBarycentrics());
  }
  return hit;
}

float3 normal_of(Hit hit, float3 way) {
  Thing thing = hit.thing;
  float3 x = float3(thing.row_x.x, thing.row_y.x, thing.row_z.x);
  float3 y = float3(thing.row_x.y, thing.row_y.y, thing.row_z.y);
  float3 z = float3(thing.row_x.z, thing.row_y.z, thing.row_z.z);
  float3 n = hit.corner.normal;
  float3 normal = cross(y, z) * n.x + cross(z, x) * n.y + cross(x, y) * n.z;
  if (dot(normal, normal) < 1e-8) {
    return -way;
  }
  normal = normalize(normal);
  return dot(normal, way) > 0.0 ? -normal : normal;
}

float2 disc_place(float pattern, int index, int count) {
  int number = int(pattern * 16.0) * count + index;
  float angle = float(number) * 2.399963;
  return float2(cos(angle), sin(angle)) * sqrt((float(number) + 0.5) / float(16 * count));
}

float3 aimed(float3 way, float2 offset) {
  float3 side = normalize(cross(way, abs(way.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
  return way + side * offset.x + cross(way, side) * offset.y;
}

#endif

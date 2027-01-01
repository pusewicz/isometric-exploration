#include "surface.slang"

static const uint BILLBOARD = 1u << 0;
static const uint CUT = 1u << 3;
static const uint ONLY_RAIN = 1u << 4;
static const float LIQUID_CUSTOM = 50.0;
static const float4 LIQUID_PAINT = float4(1.0, 1.0, 1.0, 0.9);
static const float PLAIN_LAYER = 255.0;
#include "cloth.slang"
#include "paint.slang"

[shader("vertex")]
Fragment_Input vertex_main(Vertex_Input input) {
  float3 position = lerp(input.position, input.next_position, input.params.w);
  float3 world;
  float3 normal;
  if ((input.flags & BILLBOARD) != 0) {
    float3 origin = float3(input.row_x.w, input.row_y.w, input.row_z.w);
    float3 right = normalize(frame.axis_x.xyz);
    world = origin + right * dot(input.position.xy, input.row_x.xy) + float3(0, input.position.y * input.row_y.y, 0);
    normal = float3(-right.z, 0, right.x);
  } else {
    float4 local = float4(position, 1.0);
    world = float3(dot(input.row_x, local), dot(input.row_y, local), dot(input.row_z, local));
    float3 x = float3(input.row_x.x, input.row_y.x, input.row_z.x);
    float3 y = float3(input.row_x.y, input.row_y.y, input.row_z.y);
    float3 z = float3(input.row_x.z, input.row_y.z, input.row_z.z);
    float3 n = lerp(input.normal.xyz, input.next_normal.xyz, input.params.w);
    normal = normalize(cross(y, z) * n.x + cross(z, x) * n.y + cross(x, y) * n.z);
  }
  float bend = input.surface.z;
  world.xz += bend_offset(world.xz, bend, input.params.y);
  if (input.params.z >= CLOTH_CUSTOM) {
    Cloth_Place cloth = cloth_place(input.params.z, input.position.xz);
    float3 slope_x, slope_y;
    world += cloth_offset(cloth.index, cloth.place, slope_x, slope_y);
    float2 slope = float2(slope_x.y, slope_y.y) / cloth.size;
    float2 along = normalize(float2(input.row_x.x, input.row_z.x));
    float2 across = normalize(float2(input.row_x.z, input.row_z.z));
    normal.xz -= (along * slope.x + across * slope.y) * normal.y;
    normal = normalize(normal);
  }
  Fragment_Input output;
  output.clip = mul(frame.view_projection, float4(world, 1.0));
  output.world = world;
  output.normal = normal;
  output.uv = input.uv;
  uint number = uint(input.surface.x * 255.0 + 0.5);
  uint4 pair = frame.materials[number / 2];
  uint2 look = (number & 1) == 0 ? pair.xy : pair.zw;
  float4 paint = bytes_of(look.x);
  float4 kind = bytes_of(look.y);
  output.color = float4(floor(min(paint.rgb * tone_of(input.tone), 255.0) + 0.5), paint.a) * (1.0 / 255.0);
  output.tint = input.tint;
  output.surface = float4(kind.x, kind.y, max(input.surface.y, kind.z * (1.0 / 255.0)), bend);
  if (input.params.z == LIQUID_CUSTOM) {
    output.color = LIQUID_PAINT;
    output.surface = float4(PLAIN_LAYER, float(SOLID), 0.0, 0.0);
  }
  float seen = (input.flags & CUT) != 0 ? 1.0 : 0.0;
  output.params = float4(input.params.x, input.params.y, input.params.z, (input.flags & ONLY_RAIN) != 0 ? -1.0 : seen);
  return output;
}

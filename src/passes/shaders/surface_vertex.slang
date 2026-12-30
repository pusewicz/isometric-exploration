#include "surface.slang"

static const uint BILLBOARD = 1u << 0;
static const uint CUT = 1u << 3;
static const uint ONLY_RAIN = 1u << 4;

[shader("vertex")]
Fragment_Input vertex_main(Vertex_Input input) {
  float3 world;
  float3 normal;
  if ((input.flags & BILLBOARD) != 0) {
    float3 origin = float3(input.row_x.w, input.row_y.w, input.row_z.w);
    float3 right = normalize(frame.axis_x.xyz);
    world = origin + right * dot(input.position.xy, input.row_x.xy) + float3(0, input.position.y * input.row_y.y, 0);
    normal = float3(-right.z, 0, right.x);
  } else {
    float4 local = float4(input.position, 1.0);
    world = float3(dot(input.row_x, local), dot(input.row_y, local), dot(input.row_z, local));
    float3 x = float3(input.row_x.x, input.row_y.x, input.row_z.x);
    float3 y = float3(input.row_x.y, input.row_y.y, input.row_z.y);
    float3 z = float3(input.row_x.z, input.row_y.z, input.row_z.z);
    float3 n = input.normal.xyz;
    normal = normalize(cross(y, z) * n.x + cross(z, x) * n.y + cross(x, y) * n.z);
  }
  float bend = input.surface.w;
  if (bend > 0.0) {
    float phase = dot(world.xz, float2(0.8, 0.5)) + input.params.y * 6.283;
    float gust = noise2(world.xz * 0.2 + float2(-beat() * 0.7, 0.0));
    world.xz += float2(0.9, -0.3) * bend * (0.10 * sin(beat() * 3.1 + phase) + 0.22 * gust) * (1.0 + frame.sun.w);
  }
  Fragment_Input output;
  output.clip = mul(frame.view_projection, float4(world, 1.0));
  output.world = world;
  output.normal = normal;
  output.uv = input.uv;
  output.color = input.color;
  output.tint = input.tint;
  output.surface = float4(input.surface.x * 255.0, input.surface.y * 255.0, input.surface.z, bend);
  float seen = (input.flags & CUT) != 0 ? 1.0 : 0.0;
  output.params = float4(input.params.x, input.params.y, input.params.z, (input.flags & ONLY_RAIN) != 0 ? -1.0 : seen);
  return output;
}

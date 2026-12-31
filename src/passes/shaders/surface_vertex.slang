#include "surface.slang"

static const uint BILLBOARD = 1u << 0;
static const uint CUT = 1u << 3;
static const uint ONLY_RAIN = 1u << 4;
static const float CLOTH_CUSTOM = 100.0;
#include "cloth.slang"

static const float TONE_LIMIT = 2.0;
static const uint TONE_STEPS = 1023u;

float3 tone_of(uint bits) {
  return float3(uint3(bits, bits >> 10, bits >> 20) & TONE_STEPS) * (TONE_LIMIT / float(TONE_STEPS));
}

float4 bytes_of(uint bits) {
  return float4(uint4(bits, bits >> 8, bits >> 16, bits >> 24) & 255u);
}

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
  float bend = input.surface.z;
  if (bend > 0.0) {
    float phase = dot(world.xz, float2(0.8, 0.5)) + input.params.y * 6.283;
    float gust = gust_at(world.xz);
    world.xz += frame.wind.xy * bend * (0.10 * sin(beat() * 3.1 + phase) * (0.5 + 0.5 * gust) + 0.34 * gust) * frame.wind.z;
  }
  if (input.params.z >= CLOTH_CUSTOM) {
    int index = int(input.params.z - CLOTH_CUSTOM + 0.5);
    float2 size = frame.cloth_boxes[index].zw;
    float2 place = (input.position.xz - frame.cloth_boxes[index].xy) / size;
    float3 slope_x, slope_y;
    world += cloth_offset(index, place, slope_x, slope_y);
    float2 slope = float2(slope_x.y, slope_y.y) / size;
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
  float seen = (input.flags & CUT) != 0 ? 1.0 : 0.0;
  output.params = float4(input.params.x, input.params.y, input.params.z, (input.flags & ONLY_RAIN) != 0 ? -1.0 : seen);
  return output;
}

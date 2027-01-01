#define VERTEX_STAGE
#include "blood.slang"
#include "surface.slang"

static const float MARGIN = 1.1;

[shader("vertex")]
Blood_Input vertex_main(Vertex_Input input) {
  float3 place = float3(input.row_x.w, input.row_y.w, input.row_z.w);
  float3 along = float3(input.row_x.x, input.row_y.x, input.row_z.x);
  float3 up = float3(input.row_x.y, input.row_y.y, input.row_z.y);
  float3 across = float3(input.row_x.z, input.row_y.z, input.row_z.z);
  float3 right = normalize(frame.axis_x.xyz);
  float3 above = normalize(frame.axis_y.xyz);
  float2 reach = float2(length(float2(dot(along, right), dot(across, right))) + abs(dot(up, right)),
                        length(float2(dot(along, above), dot(across, above))) + abs(dot(up, above)));
  float2 offset = (input.uv * 2.0 - 1.0) * reach * MARGIN;
  Blood_Input output;
  output.clip = mul(frame.view_projection, float4(place + right * offset.x + above * offset.y, 1.0));
  output.place = place;
  output.along = along / dot(along, along);
  output.up = up / dot(up, up);
  output.across = across / dot(across, across);
  output.life = float4(input.tint.rgb, input.params.y);
  output.kind = input.params.z;
  return output;
}

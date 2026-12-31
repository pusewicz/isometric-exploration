#define VERTEX_STAGE
#include "firefly.slang"
#include "particles.slang"
#include "surface.slang"

static const float BODY_SIZE = 0.05;
static const float BODY_PIXELS = 1.2;
static const float2 VIEW_TAPS[5] = {float2(0, 0), float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1)};

float seen_part(float3 place, float3 right, float3 up, float size) {
  float seen = 0.0;
  for (int i = 0; i < 5; i++) {
    float3 q = screen_of(place + (right * VIEW_TAPS[i].x + up * VIEW_TAPS[i].y) * size);
    seen += q.z < depth_at(int2(q.xy * frame.size.xy)) ? 0.2 : 0.0;
  }
  return seen;
}

[shader("vertex")]
Firefly_Input vertex_main(Vertex_Input input) {
  float3 place = float3(input.row_x.w, input.row_y.w, input.row_z.w);
  float3 right = normalize(frame.axis_x.xyz);
  float3 up = normalize(frame.axis_y.xyz);
  float2 offset = (input.uv * 2.0 - 1.0) * FIREFLY_LIGHT_REACH;
  float body = max(BODY_SIZE, pixel_width(place) * BODY_PIXELS);
  Firefly_Input output;
  output.clip = mul(frame.view_projection, float4(place + right * offset.x + up * offset.y, 1.0));
  output.offset = offset;
  output.place = place;
  output.color = input.tint.rgb * input.params.z;
  output.bloom = float2(seen_part(place, right, up, body), body);
  return output;
}

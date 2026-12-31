#define VERTEX_STAGE
#include "puff.slang"
#include "surface.slang"

static const float PUFF_CUSTOM = 2.0;
static const float BRIGHTEST_LAMPS = 0.3;

float3 lamp_part(float3 at, float4 position_radius, float4 color_shadow) {
  float reach = saturate(1.0 - length(position_radius.xyz - at) / position_radius.w);
  float amount = reach * reach;
  if (amount > 0.004 && color_shadow.w > 0.5 && has(SHADOWS)) {
    amount *= lamp_visibility(at, position_radius.xyz, 0.5);
  }
  return color_shadow.rgb * amount;
}

[shader("vertex")]
Puff_Input vertex_main(Vertex_Input input) {
  float3 origin = float3(input.row_x.w, input.row_y.w, input.row_z.w);
  float3 right = normalize(frame.axis_x.xyz);
  float3 world = origin + right * dot(input.position.xy, input.row_x.xy) + float3(0.0, input.position.y * input.row_y.y, 0.0);
  float3 at = lerp(origin, world, 0.5);
  float visible = has(SHADOWS) ? sun_tap(at, float3(0.0)) : 1.0;
  float cloud = cloud_light(at);
  float shade = lerp(1.0 - look(0), 1.0, visible);
  float3 lamps = 0.0;
  float3 toward = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    float3 part = lamp_part(at, frame.lights[i].position_radius, frame.lights[i].color_shadow);
    lamps += part;
    toward += normalize(frame.lights[i].position_radius.xyz - at + 0.0001) * luma(part);
  }
  float3 bounce = bounce_light() * cloud;
  Puff_Input output;
  output.clip = mul(frame.view_projection, float4(world, 1.0));
  output.world = world;
  output.uv = input.uv;
  output.life = float3(input.params.z - PUFF_CUSTOM, input.params.y, input.row_y.y);
  output.tint = input.tint.rgb;
  output.sun = frame.sun_color.rgb * cloud * visible;
  output.above = frame.ambient_up.rgb * shade;
  output.below = (frame.ambient_down.rgb + bounce) * shade;
  output.lamps = lamps / max(luma(lamps) / BRIGHTEST_LAMPS, 1.0);
  output.toward_lamps = toward / max(luma(lamps), 0.0001);
  return output;
}

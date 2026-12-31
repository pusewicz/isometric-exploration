#include "screen.slang"

static const float3 OUTLINE_COLOR = float3(0.95, 0.84, 0.58);
static const float OUTLINE_WIDTH = 0.026;
static const float OUTLINE_POWER = 0.9;
static const float ITEM_REACH = 0.34;
static const float LEAST_HIDDEN = 0.06;
static const int OUTLINE_TAPS = 12;
static const int ITEM_TAPS = 24;

float2 mask_at(int2 at) {
  return color_texture.SampleLevel(uv_of(limit(at)), 0.0).xy;
}

float2 around(int index, float count, float turn) {
  float angle = (float(index) + turn) / count * 6.283;
  return float2(cos(angle), sin(angle));
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  int2 at = int2(position.xy);
  float width = max(OUTLINE_WIDTH / frame.grid.w, 1.0) * frame.grid.z;
  if (mask_at(at).y > 0.5) {
    discard;
  }
  float near = 0.0;
  for (int i = 0; i < OUTLINE_TAPS; i++) {
    float2 offset = around(i, float(OUTLINE_TAPS), 0.5) * width;
    near = max(near, max(mask_at(int2(position.xy + offset)).x, mask_at(int2(position.xy + offset * 0.5)).x));
  }
  if (near < 0.5) {
    discard;
  }
  float reach = ITEM_REACH / frame.grid.w * frame.grid.z;
  float2 sum = 0.0;
  for (int i = 0; i < ITEM_TAPS; i++) {
    float part = sqrt((float(i) + 0.5) / float(ITEM_TAPS));
    sum += mask_at(int2(position.xy + around(i, 2.618034, 0.0) * reach * part));
  }
  float hidden = sum.x / float(ITEM_TAPS);
  float large = smoothstep(0.5, 0.8, sum.x / max(sum.y, 1.0)) * smoothstep(LEAST_HIDDEN, LEAST_HIDDEN * 2.0, hidden);
  return float4(OUTLINE_COLOR * OUTLINE_COLOR, large * OUTLINE_POWER);
}

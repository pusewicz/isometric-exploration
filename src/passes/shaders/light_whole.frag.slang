#include "light.slang"
#include "whole.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  Pixel p = whole_at(int2(position.xy));
  if (!p.whole) {
    return float4(0.0, 0.0, 0.0, NOT_WHOLE);
  }
  return light_of(p);
}

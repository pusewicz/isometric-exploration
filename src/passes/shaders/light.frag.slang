#define TRACED_STAGE
#include "light.slang"

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  return light_of(pixel_at(int2(position.xy)));
}

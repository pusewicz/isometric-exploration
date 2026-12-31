#ifndef PAINT_SLANG
#define PAINT_SLANG

static const float TONE_LIMIT = 2.0;
static const uint TONE_STEPS = 1023u;

float3 tone_of(uint bits) {
  return float3(uint3(bits, bits >> 10, bits >> 20) & TONE_STEPS) * (TONE_LIMIT / float(TONE_STEPS));
}

float4 bytes_of(uint bits) {
  return float4(uint4(bits, bits >> 8, bits >> 16, bits >> 24) & 255u);
}

#endif

#include "surface.slang"

float3 bumped(float3 normal, float3 world, float height, float amount) {
  float3 across = ddx(world);
  float3 down = ddy(world);
  float3 first = cross(down, normal);
  float3 second = cross(normal, across);
  float size = dot(across, first);
  float3 slope = (ddx(height) * first + ddy(height) * second) * sign(size);
  return normalize(abs(size) * normal - slope * amount + normal * 1e-9);
}

static const float CUT_ROOM = 0.1;

bool is_cut(Fragment_Input input) {
  if (frame.cut.w < 0.5 || input.params.w < 0.5) {
    return false;
  }
  float before = frame.cut.z - dot(input.world.xz - frame.eye.xz, frame.forward.xz);
  if (before < CUT_ROOM) {
    return false;
  }
  float2 native = floor(input.clip.xy / frame.grid.z);
  float away = length((native + 0.5 - frame.cut.xy) / frame.cut_size.xy);
  return bayer4(int2(native) + int2(frame.grid.xy)) >= 1.0 - smoothstep(1.0, 0.72, away) * smoothstep(CUT_ROOM, CUT_ROOM * 2.0, before);
}

Surface surface_read(Fragment_Input input) {
  Surface s;
  s.albedo = input.color.rgb * input.tint.rgb;
  s.alpha = 1.0;
  s.kind = int(input.surface.y + 0.5);
  s.glow = saturate(input.surface.z + input.tint.a - 1.0);
  s.shine = input.color.a;
  s.height = 0.0;
  s.id = int(input.params.x + 0.5) & 255;
  float3 face = normalize(cross(ddx(input.world), ddy(input.world)));
  face *= dot(face, view_direction(input.world)) > 0.0 ? -1.0 : 1.0;
  float3 normal = dot(input.normal, input.normal) > 0.0001 ? normalize(input.normal) : face;
  s.normal = dot(normal, face) < 0.0 ? -normal : normal;
  if (s.kind == CUTOUT) {
    s.normal = normal;
  }
  scene_surface(s, input);
  if (s.alpha < 0.5) {
    discard;
  }
  return s;
}

#ifdef SHADOW_STAGE

[shader("fragment")]
float fragment_main(Fragment_Input input) : SV_Target0 {
  surface_read(input);
  return input.params.w < -0.5 ? -input.clip.z : input.clip.z;
}

#else

struct Targets {
  float4 albedo : SV_Target0;
  float4 normal : SV_Target1;
  float4 material : SV_Target2;
  float depth : SV_Target3;
}

[shader("fragment")]
Targets fragment_main(Fragment_Input input) {
  Surface s = surface_read(input);
  if (is_cut(input)) {
    discard;
  }
  if (is_mirror() && (input.world.y < frame.water.x || s.kind == WATER || s.kind == UNLIT)) {
    discard;
  }
  Targets output;
  output.albedo = float4(saturate(s.albedo), 1.0);
  output.normal = float4(s.normal, s.height);
  output.material = float4(float(s.id) / 255.0, s.shine, float(s.kind) / 255.0, s.glow);
  output.depth = dot(input.world - frame.eye.xyz, frame.forward.xyz);
  return output;
}

#endif

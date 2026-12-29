#include "screen.slang"

float sun_tap(float3 world, float3 normal) {
  float texel = frame.sun_color.w;
  float3 moved = world + normal * texel * 2.5 + frame.sun.xyz * texel * 2.0;
  float4 clip = mul(frame.sun_projection, float4(moved, 1.0));
  float2 uv = clip.xy * float2(0.5, -0.5) + 0.5;
  if (any(uv < 0.0) || any(uv > 1.0)) {
    return 1.0;
  }
  return shadow_texture.SampleLevel(uv, 0.0) < clip.z ? 0.0 : 1.0;
}

float sun_visibility(Pixel p) {
  if (!has(SHADOWS)) {
    return 1.0;
  }
  int2 middle = middle_of(p.at);
  if (id_at(middle) != p.id) {
    return sun_tap(p.world, p.normal);
  }
  return sun_tap(world_at(middle, depth_at(middle)), p.normal);
}

float occlusion_here(int2 at) {
  if (!has(OCCLUSION)) {
    return 1.0;
  }
  float center = depth_at(at);
  float sum = 0.0;
  float weight = 0.0;
  for (int y = -2; y < 2; y++) {
    for (int x = -2; x < 2; x++) {
      int2 q = limit(at + int2(x, y));
      float near = abs(depth_at(q) - center) < 0.4 ? 1.0 : 0.02;
      sum += occlusion_texture.SampleLevel(uv_of(q), 0.0) * near;
      weight += near;
    }
  }
  return pow(sum / weight, frame.occlusion.y);
}

float lamp_visibility(Pixel p, float3 lamp) {
  float3 start = p.world + p.normal * 0.06;
  float3 path = lamp - start;
  static const int STEPS = 20;
  float jitter = pattern_at(p.at);
  for (int i = 0; i < STEPS; i++) {
    float t = (float(i) + 0.2 + 0.7 * jitter) / float(STEPS);
    float3 q = screen_of(start + path * t * 0.92);
    if (any(q.xy < 0.0) || any(q.xy > 1.0)) {
      return 1.0;
    }
    float behind = q.z - depth_at(int2(q.xy * frame.size.xy));
    if (behind > 0.07 && behind < 1.1) {
      return 0.0;
    }
  }
  return 1.0;
}

float3 lamp_light(Pixel p, Light light) {
  float3 offset = light.position_radius.xyz - p.world;
  float distance = length(offset);
  float reach = saturate(1.0 - distance / light.position_radius.w);
  if (reach <= 0.0) {
    return 0.0;
  }
  float facing = saturate(dot(p.normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
  float amount = reach * reach * facing;
  if (amount > 0.004 && light.color_shadow.w > 0.5 && has(SHADOWS)) {
    amount *= lamp_visibility(p, light.position_radius.xyz);
  }
  return light.color_shadow.rgb * amount;
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  Pixel p = pixel_at(int2(position.xy));
  if (p.empty) {
    return float4(frame.outside.rgb * frame.outside.rgb, 1.0);
  }
  float3 albedo = p.albedo * p.albedo;
  if (p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    return float4(albedo, 1.0);
  }
  float facing = dot(p.normal, frame.sun.xyz);
  float visible = sun_visibility(p);
  float hidden = occlusion_here(p.at);
  float3 light = lerp(frame.ambient_down.rgb, frame.ambient_up.rgb, p.normal.y * 0.5 + 0.5);
  light *= hidden * lerp(1.0 - look(0), 1.0, visible);
  float direct = saturate(facing) * visible * lerp(1.0, hidden, 0.45);
  light += frame.sun_color.rgb * direct;
  for (int i = 0; i < int(frame.counts.y); i++) {
    light += lamp_light(p, frame.lights[i]) * lerp(1.0, hidden, 0.7);
  }
  float3 color = albedo * light;
  float3 middle = normalize(frame.sun.xyz - normalize(view_direction(p.world)));
  float glint = pow(saturate(dot(p.normal, middle)), lerp(8.0, 40.0, p.shine)) * p.shine * visible * step(0.0, facing);
  color += frame.sun_color.rgb * glint * look(1) * lerp(float3(1.0), p.albedo, 0.5);
  color = lerp(color, albedo * 2.0, p.glow);
  if (frame.outside.w > 0.0) {
    float far = smoothstep(14.0, 52.0, length(p.world - frame.eye.xyz)) * frame.outside.w;
    color = lerp(color, frame.outside.rgb * frame.outside.rgb, far);
  }
  return float4(color, 1.0);
}

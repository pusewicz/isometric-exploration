#include "wet.slang"
#include "water.slang"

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

float3 lamp_light(Pixel p, Wet wet, float4 position_radius, float4 color_shadow, inout float3 mirrored) {
  float3 offset = position_radius.xyz - p.world;
  float distance = length(offset);
  float reach = saturate(1.0 - distance / position_radius.w);
  if (reach <= 0.0) {
    return 0.0;
  }
  float facing = saturate(dot(p.normal, offset / max(distance, 0.001)) * 0.8 + 0.2);
  float amount = reach * reach * facing;
  if (amount > 0.004 && color_shadow.w > 0.5 && has(SHADOWS)) {
    amount *= lamp_visibility(p, position_radius.xyz);
  }
  if (wet.film > 0.0) {
    mirrored += color_shadow.rgb * wet_mirror(p, wet, offset / max(distance, 0.001)) * amount / max(facing, 0.05);
  }
  return color_shadow.rgb * amount;
}

float edge_turn(Pixel p, int2 along, float3 axis) {
  float turn = 0.0;
  for (int side = -1; side <= 1; side += 2) {
    int2 q = limit(p.at + along * side);
    if (id_at(q) != p.id || abs(depth_at(q) - p.depth) > 0.35) {
      continue;
    }
    float3 other = normal_texture.SampleLevel(uv_of(q), 0.0).xyz;
    turn += dot(other - p.normal, axis) * float(side);
  }
  return turn;
}

float worn_edge(Pixel p) {
  int reach = max(samples() / 2, 1);
  float turn = edge_turn(p, int2(reach, 0), normalize(frame.axis_x.xyz))
             - edge_turn(p, int2(0, reach), normalize(frame.axis_y.xyz));
  return turn > 0.0 ? smoothstep(0.6, 1.3, turn) : -smoothstep(0.55, 1.3, -turn);
}

float3 figure_light(Pixel p, float lit) {
  float toward = saturate(-dot(p.normal, normalize(view_direction(p.world))));
  float rim = pow(1.0 - toward, 3.0) * saturate(p.normal.y + 0.6);
  return lerp(luma(frame.ambient_up.rgb), frame.ambient_up.rgb, 0.4) * (1.0 - lit) * (0.45 + 0.55 * toward + 1.6 * rim) * look(9);
}

[shader("fragment")]
float4 fragment_main(float4 position : SV_Position) : SV_Target0 {
  Pixel p = pixel_at(int2(position.xy));
  if (p.empty) {
    return float4(frame.outside.rgb * frame.outside.rgb, 1.0);
  }
  if (is_mirror() && (p.kind == FLAME || p.kind == EMBER)) {
    float3 fire = palette_color(int(p.albedo.r * 255.0 + 0.5));
    return float4(fire * fire, 1.0);
  }
  float3 albedo = p.albedo * p.albedo;
  if (p.kind == UNLIT || p.kind == FLAME || p.kind == EMBER) {
    return float4(albedo, 1.0);
  }
  if (p.kind == SOLID || p.kind == FIGURE) {
    float edge = worn_edge(p);
    albedo *= edge > 0.0 ? 1.0 + edge * look(8) : 1.0 + edge * 0.45;
  }
  Wet wet = wet_at(p);
  albedo = wet_color(albedo, wet.soaked);
  float shine = max(p.shine, wet.film * 0.7);
  if (p.kind == WATER) {
    wet.normal = water_normal(p.world.xz);
  }
  float facing = dot(p.normal, frame.sun.xyz);
  float visible = sun_visibility(p);
  float hidden = occlusion_here(p.at);
  float3 sun_color = frame.sun_color.rgb * cloud_light(p.world);
  float3 light = lerp(frame.ambient_down.rgb, frame.ambient_up.rgb, p.normal.y * 0.5 + 0.5);
  light *= hidden * lerp(1.0 - look(0), 1.0, visible);
  float direct = saturate(facing) * visible * lerp(1.0, hidden, 0.45);
  light += sun_color * direct;
  if (p.kind == FIGURE) {
    light += figure_light(p, saturate(facing) * visible);
  }
  float3 mirrored = 0.0;
  for (int i = 0; i < int(frame.counts.y); i++) {
    light += lamp_light(p, wet, frame.lights[i].position_radius, frame.lights[i].color_shadow, mirrored) * lerp(1.0, hidden, 0.7);
  }
  float3 color = albedo * light;
  if (p.kind == WATER) {
    color = water_color(color, p.at, p.world, p.depth, p.id, wet.normal);
  }
  float3 middle = normalize(frame.sun.xyz - normalize(view_direction(p.world)));
  float glint = pow(saturate(dot(wet.normal, middle)), p.kind == WATER ? WATER_GLINT : lerp(24.0, 110.0, shine)) * shine * 2.0 * visible * step(0.0, facing);
  color += sun_color * glint * look(1) * lerp(float3(1.0), p.albedo, 0.5);
  if (wet.film > 0.0) {
    color += mirrored + wet_sky(p, wet, hidden);
  }
  color = lerp(color, albedo * 2.0, p.glow);
  if (frame.outside.w > 0.0) {
    float far = smoothstep(14.0, 52.0, length(p.world - frame.eye.xyz)) * frame.outside.w;
    color = lerp(color, frame.outside.rgb * frame.outside.rgb, far);
  }
  return float4(color, 1.0);
}

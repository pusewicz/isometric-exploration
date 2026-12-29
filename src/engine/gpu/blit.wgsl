struct Area {
  offset: vec2f,
  scale: vec2f,
}

struct Corner {
  @builtin(position) position: vec4f,
  @location(0) uv: vec2f,
}

@group(0) @binding(0) var<uniform> area: Area;
@group(0) @binding(1) var picture: texture_2d<f32>;
@group(0) @binding(2) var picture_sampler: sampler;

@vertex
fn vertex_main(@builtin(vertex_index) index: u32) -> Corner {
  let place = vec2f(f32((index << 1u) & 2u), f32(index & 2u));
  var corner: Corner;
  corner.position = vec4f(place * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0.0, 1.0);
  corner.uv = area.offset + place * area.scale;
  return corner;
}

@fragment
fn fragment_main(corner: Corner) -> @location(0) vec4f {
  return textureSampleLevel(picture, picture_sampler, corner.uv, 0.0);
}

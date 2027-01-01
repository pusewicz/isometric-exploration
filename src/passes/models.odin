package passes

import "core:log"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"
import "engine:renderer"

@(private)
MAX_MESHES :: 2048

@(private)
Model_Set :: struct {
  vertices: ^sdl.GPUBuffer,
  indices:  ^sdl.GPUBuffer,
  tiles:    ^sdl.GPUTexture,
  poses:    ^sdl.GPUTexture,
  plan:     Plan,
  rays:     Ray_Models,
  meshes:   [dynamic; MAX_MESHES]Mesh_Range,
  order:    [dynamic; MAX_MESHES]int,
  parts:    shared.Model_Parts,
}

@(private)
Mesh_Range :: struct {
  first_index:  u32,
  index_count:  u32,
  first_vertex: i32,
  low:          [3]f32,
  high:         [3]f32,
}

@(private)
model_set_load :: proc(
  set: ^Model_Set,
  base: ^renderer.Renderer,
  assets: shared.Scene_Assets,
  rays := false,
) -> bool {
  pack, opened := shared.pack_open(assets.models)
  if !opened {
    log.error("A model file is damaged")
    return false
  }
  if len(pack.meshes) > MAX_MESHES {
    log.error("A model file has too many meshes")
    return false
  }
  created: Model_Set
  if !model_set_create(&created, base, &pack, assets, rays) {
    model_set_destroy(&created, base)
    return false
  }
  model_set_destroy(set, base)
  set^ = created
  return true
}

@(private)
model_set_destroy :: proc(set: ^Model_Set, base: ^renderer.Renderer) {
  gpu.ReleaseBuffer(base.device, set.vertices)
  gpu.ReleaseBuffer(base.device, set.indices)
  gpu.ReleaseTexture(base.device, set.tiles)
  gpu.ReleaseTexture(base.device, set.poses)
  plan_destroy(&set.plan, base)
  ray_models_destroy(&set.rays)
  set^ = {}
}

@(private = "file")
model_set_create :: proc(
  set: ^Model_Set,
  base: ^renderer.Renderer,
  pack: ^shared.Pack,
  assets: shared.Scene_Assets,
  rays: bool,
) -> bool {
  for mesh in pack.meshes {
    range := Mesh_Range {
      first_index  = u32(mesh.first_index),
      first_vertex = i32(mesh.first_vertex),
    }
    for axis in 0 ..< 3 {
      range.low[axis] = f32(mesh.low[axis])
      range.high[axis] = f32(mesh.high[axis])
    }
    append(&set.meshes, range)
  }
  order_meshes(set, pack)
  set.vertices = buffer_create(
    base,
    {.VERTEX},
    pack.vertices * size_of(shared.Pack_Vertex),
    rays,
  ) or_return
  set.indices = buffer_create(base, {.INDEX}, pack.indices * size_of(u32le), rays) or_return
  image := renderer.image_decode(assets.textures, context.temp_allocator) or_return
  set.tiles = tiles_load(base, image) or_return
  plan_create(&set.plan, base, image) or_return
  if rays {
    ray_models_create(&set.rays, pack, set.vertices, set.indices)
  }
  for part in shared.Model_Part {
    if len(assets.parts[part]) > 0 {
      part_load(set, base, pack, assets, part) or_return
    }
  }
  return plan_upload(&set.plan, base)
}

@(private)
model_part_load :: proc(
  set: ^Model_Set,
  base: ^renderer.Renderer,
  assets: shared.Scene_Assets,
  part: shared.Model_Part,
) -> bool {
  pack, opened := shared.pack_open(assets.models)
  if !opened || set.vertices == nil {
    log.error("A part of the models came before its list")
    return false
  }
  part_load(set, base, &pack, assets, part) or_return
  return plan_upload(&set.plan, base)
}

@(private = "file")
part_load :: proc(
  set: ^Model_Set,
  base: ^renderer.Renderer,
  pack: ^shared.Pack,
  assets: shared.Scene_Assets,
  part: shared.Model_Part,
) -> bool {
  range := shared.pack_range(pack, part)
  if range.vertices > 0 {
    vertex_size := range.vertices * size_of(shared.Pack_Vertex)
    size := vertex_size + range.indices * size_of(u32le)
    transfer := renderer.transfer_create(base, .UPLOAD, size) or_return
    defer gpu.ReleaseTransferBuffer(base.device, transfer)
    mapped := ([^]u8)(gpu.MapTransferBuffer(base.device, transfer, false))
    commands := gpu.AcquireCommandBuffer(base.device) if mapped != nil else nil
    if commands == nil {
      return renderer.report("Cannot upload the models")
    }
    vertices := slice.reinterpret([]shared.Pack_Vertex, mapped[:vertex_size])
    indices := slice.reinterpret([]u32le, mapped[vertex_size:size])
    opened := shared.part_open(pack, part, assets.parts[part], vertices, indices)
    if opened && part == .Wardrobe {
      opened = poses_load(set, base, pack, range, vertices)
    }
    if opened {
      plan_fill(&set.plan, pack, part, vertices, indices, assets.materials)
      ray_models_fill(&set.rays, pack, part, vertices, assets.materials)
    }
    gpu.UnmapTransferBuffer(base.device, transfer)
    pass := gpu.BeginCopyPass(commands)
    if opened {
      gpu.UploadToBuffer(
        pass,
        {transfer_buffer = transfer},
        {
          buffer = set.vertices,
          offset = u32(range.first_vertex * size_of(shared.Pack_Vertex)),
          size = u32(vertex_size),
        },
        false,
      )
      gpu.UploadToBuffer(
        pass,
        {transfer_buffer = transfer, offset = u32(vertex_size)},
        {
          buffer = set.indices,
          offset = u32(range.first_index * size_of(u32le)),
          size = u32(size - vertex_size),
        },
        false,
      )
    }
    gpu.EndCopyPass(pass)
    if !gpu.SubmitCommandBuffer(commands) {
      return renderer.report("Cannot upload the models")
    }
    if !opened {
      log.errorf("The models of %v are damaged", part)
      return false
    }
  }
  for &mesh, index in pack.meshes {
    if int(mesh.part) == int(part) {
      set.meshes[index].index_count = u32(mesh.index_count)
    }
  }
  set.parts += {part}
  return true
}

@(private = "file")
poses_load :: proc(
  set: ^Model_Set,
  base: ^renderer.Renderer,
  pack: ^shared.Pack,
  range: shared.Pack_Range,
  vertices: []shared.Pack_Vertex,
) -> bool {
  index := shared.pack_mesh(pack, shared.FIGURE_POSES) or_return
  mesh := &pack.meshes[index]
  first := int(mesh.first_vertex)
  source := vertices[first - range.first_vertex:][:mesh.vertex_count]
  rows := make([][4]f32, len(source), context.temp_allocator)
  size := shared.pack_poses(pack, source, rows) or_return
  format := sdl.GPUTextureFormat.R32G32B32A32_FLOAT
  poses := renderer.texture_create(base, size, {.SAMPLER}, format) or_return
  if !renderer.texture_fill(base, poses, size, slice.to_bytes(rows)) {
    gpu.ReleaseTexture(base.device, poses)
    return false
  }
  gpu.ReleaseTexture(base.device, set.poses)
  set.poses = poses
  set.rays.poses = first
  return true
}

@(private = "file")
order_meshes :: proc(set: ^Model_Set, pack: ^shared.Pack) {
  is_ground: [MAX_MESHES]bool
  for &node in pack.nodes {
    if node.mesh >= 0 && strings.has_prefix(shared.pack_text(&node.name), "ground") {
      is_ground[node.mesh] = true
    }
  }
  for ground in ([?]bool{false, true}) {
    for index in 0 ..< len(set.meshes) {
      if is_ground[index] == ground {
        append(&set.order, index)
      }
    }
  }
}

@(private = "file")
buffer_create :: proc(
  base: ^renderer.Renderer,
  usage: sdl.GPUBufferUsageFlags,
  size: int,
  rays: bool,
) -> (
  buffer: ^sdl.GPUBuffer,
  ok: bool,
) {
  info := sdl.GPUBufferCreateInfo {
    usage = usage,
    size  = u32(max(size, 16)),
  }
  create := gpu.ray_buffer_create if rays else gpu.CreateBuffer
  buffer = create(base.device, info)
  if buffer == nil {
    return nil, renderer.report("Cannot create a buffer")
  }
  return buffer, true
}

@(private = "file")
tiles_load :: proc(
  base: ^renderer.Renderer,
  image: renderer.Image,
) -> (
  texture: ^sdl.GPUTexture,
  ok: bool,
) {
  size := image.size.x
  if size <= 0 || image.size.y % size != 0 {
    log.errorf("A texture strip of %v has no square tiles", image.size)
    return nil, false
  }
  layers := image.size.y / size
  levels := 1
  for size >> uint(levels) > 0 {
    levels += 1
  }
  texture = gpu.CreateTexture(
    base.device,
    {
      type = .D2_ARRAY,
      format = renderer.PICTURE_FORMAT,
      usage = {.SAMPLER, .COLOR_TARGET},
      width = u32(size),
      height = u32(size),
      layer_count_or_depth = u32(max(layers, 2)),
      num_levels = u32(levels),
    },
  )
  if texture == nil {
    return nil, renderer.report("Cannot create the tiles")
  }
  bytes := slice.to_bytes(image.pixels)
  stream, created := renderer.stream_create(base, {.VERTEX}, len(bytes))
  if !created {
    gpu.ReleaseTexture(base.device, texture)
    return nil, false
  }
  defer renderer.stream_destroy(base, &stream)
  mapped, mapped_ok := renderer.stream_map(base, &stream)
  commands := gpu.AcquireCommandBuffer(base.device) if mapped_ok else nil
  if commands == nil {
    gpu.ReleaseTexture(base.device, texture)
    return nil, renderer.report("Cannot upload the tiles")
  }
  copy(mapped, bytes)
  gpu.UnmapTransferBuffer(base.device, stream.transfer)
  pass := gpu.BeginCopyPass(commands)
  for layer in 0 ..< layers {
    gpu.UploadToTexture(
      pass,
      {
        transfer_buffer = stream.transfer,
        offset = u32(layer * size * size * size_of([4]u8)),
        pixels_per_row = u32(size),
        rows_per_layer = u32(size),
      },
      {texture = texture, layer = u32(layer), w = u32(size), h = u32(size), d = 1},
      false,
    )
  }
  gpu.EndCopyPass(pass)
  if levels > 1 {
    gpu.GenerateMipmaps(commands, texture)
  }
  if !gpu.SubmitCommandBuffer(commands) {
    gpu.ReleaseTexture(base.device, texture)
    return nil, renderer.report("Cannot upload the tiles")
  }
  return texture, true
}

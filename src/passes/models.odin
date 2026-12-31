package passes

import "core:log"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"
import "engine:renderer"

@(private)
MAX_MESHES :: 1024

@(private)
Model_Set :: struct {
  vertices: ^sdl.GPUBuffer,
  indices:  ^sdl.GPUBuffer,
  tiles:    ^sdl.GPUTexture,
  plan:     ^sdl.GPUTexture,
  rays:     Ray_Models,
  meshes:   [dynamic; MAX_MESHES]Mesh_Range,
  order:    [dynamic; MAX_MESHES]int,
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
  gpu.ReleaseTexture(base.device, set.plan)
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
      index_count  = u32(mesh.index_count),
      first_vertex = i32(mesh.first_vertex),
    }
    for axis in 0 ..< 3 {
      range.low[axis] = f32(mesh.low[axis])
      range.high[axis] = f32(mesh.high[axis])
    }
    append(&set.meshes, range)
  }
  order_meshes(set, pack)
  set.vertices = buffer_load(base, {.VERTEX}, slice.to_bytes(pack.vertices)) or_return
  set.indices = buffer_load(base, {.INDEX}, pack.indices) or_return
  image := renderer.image_decode(assets.textures, context.temp_allocator) or_return
  set.tiles = tiles_load(base, image) or_return
  set.plan = plan_load(base, pack, assets.materials, image) or_return
  if rays {
    ray_models_load(&set.rays, pack, assets.materials)
  }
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
buffer_load :: proc(
  base: ^renderer.Renderer,
  usage: sdl.GPUBufferUsageFlags,
  bytes: []u8,
) -> (
  buffer: ^sdl.GPUBuffer,
  ok: bool,
) {
  stream := renderer.stream_create(base, usage, max(len(bytes), 16)) or_return
  mapped, mapped_ok := renderer.stream_map(base, &stream)
  commands := gpu.AcquireCommandBuffer(base.device) if mapped_ok else nil
  if commands == nil {
    renderer.stream_destroy(base, &stream)
    return nil, renderer.report("Cannot upload the models")
  }
  copy(mapped, bytes)
  renderer.stream_upload(base, commands, &stream, stream.size)
  if !gpu.SubmitCommandBuffer(commands) {
    renderer.stream_destroy(base, &stream)
    return nil, renderer.report("Cannot upload the models")
  }
  gpu.ReleaseTransferBuffer(base.device, stream.transfer)
  return stream.buffer, true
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

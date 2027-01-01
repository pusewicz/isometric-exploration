package passes

import "core:slice"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"

@(private)
RAY_TEXTURES :: 12
@(private = "file")
TILES_SLOT :: 11

@(private = "file")
Ray_Data :: struct {
  rows:   [3][4]f32,
  params: [4]f32,
  shape:  [4]u32,
}

@(private)
Ray_Models :: struct {
  models:   ^gpu.Ray_Models,
  meshes:   [dynamic; MAX_MESHES]gpu.Ray_Mesh,
  vertices: [dynamic; MAX_MESHES]int,
  bends:    [dynamic; MAX_MESHES]bool,
}

@(private)
Rays_Pass :: struct {
  on:    bool,
  ready: bool,
  scene: ^gpu.Ray_Scene,
  bend:  ^gpu.Ray_Pipeline,
  lamps: ^gpu.Ray_Pipeline,
}

@(private = "file", rodata)
RAY_NAMES := [RAY_TEXTURES]gpu.Ray_Name {
  {"color_texture", .Nearest},
  {"albedo_texture", .Nearest},
  {"normal_texture", .Nearest},
  {"material_texture", .Nearest},
  {"depth_texture", .Nearest},
  {"shadow_texture", .Nearest},
  {"occlusion_texture", .Nearest},
  {"mist_texture", .Smooth},
  {"rain_texture", .Nearest},
  {"palette_texture", .Nearest},
  {"swept_texture", .Smooth},
  {"tiles", .Repeat},
}

@(private)
rays_pass_init :: proc(pass: ^Rays_Pass, wanted: bool) -> bool {
  pass.on = wanted && gpu.rays_supported()
  if !pass.on {
    return true
  }
  names := RAY_NAMES
  pass.scene = gpu.ray_scene_create()
  pass.bend = gpu.ray_pipeline_create(RAYS_BEND, names[:])
  pass.lamps = gpu.ray_pipeline_create(RAYS_LAMPS, names[:])
  if pass.bend == nil || pass.lamps == nil {
    rays_pass_destroy(pass)
  }
  return true
}

@(private)
rays_pass_destroy :: proc(pass: ^Rays_Pass) {
  gpu.ray_scene_destroy(pass.scene)
  for pipeline in ([?]^gpu.Ray_Pipeline{pass.bend, pass.lamps}) {
    gpu.ray_pipeline_destroy(pipeline)
  }
  pass^ = {}
}

@(private)
ray_models_create :: proc(set: ^Ray_Models, pack: ^shared.Pack) {
  set.models = gpu.ray_models_create(
    pack.vertices * size_of(shared.Pack_Vertex),
    pack.indices * size_of(u32le),
    size_of(shared.Pack_Vertex),
    len(pack.meshes),
  )
  resize(&set.meshes, len(pack.meshes))
  resize(&set.vertices, len(pack.meshes))
  resize(&set.bends, len(pack.meshes))
}

@(private)
ray_models_fill :: proc(
  set: ^Ray_Models,
  pack: ^shared.Pack,
  part: shared.Model_Part,
  vertices: []shared.Pack_Vertex,
  indices: []u32le,
  materials: []shared.Material,
) {
  if set.models == nil {
    return
  }
  kinds: [shared.MAX_MATERIALS]shared.Material_Kind
  for &name, index in pack.materials {
    if place, found := shared.material_named(materials, shared.pack_text(&name), index); found {
      kinds[index] = materials[place].kind
    }
  }
  range := shared.pack_range(pack, part)
  gpu.ray_models_fill(
    set.models,
    range.first_vertex * size_of(shared.Pack_Vertex),
    slice.to_bytes(vertices),
    range.first_index * size_of(u32le),
    slice.to_bytes(indices),
  )
  for &mesh, index in pack.meshes {
    if int(mesh.part) != int(part) {
      continue
    }
    solid, bends, leaves := true, false, true
    first := int(mesh.first_vertex) - range.first_vertex
    for &vertex in vertices[first:][:mesh.vertex_count] {
      kind := kinds[vertex.material]
      solid &= kind != .Cutout && kind != .Flame
      leaves &= kind == .Cutout
      bends |= vertex.bend > 0
    }
    set.meshes[index] = {
      first_index  = u32(mesh.first_index),
      index_count  = u32(mesh.index_count),
      first_vertex = u32(mesh.first_vertex),
      solid        = solid,
    }
    set.vertices[index] = int(mesh.vertex_count)
    set.bends[index] = bends && !leaves
    gpu.ray_models_set_mesh(set.models, index, set.meshes[index])
  }
}

@(private)
ray_models_destroy :: proc(set: ^Ray_Models) {
  gpu.ray_models_destroy(set.models)
  set^ = {}
}

@(private)
rays_build :: proc(
  pass: ^Rays_Pass,
  commands: ^sdl.GPUCommandBuffer,
  set: ^Ray_Models,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) -> bool {
  pass.ready = false
  if !pass.on || stage.rays.power < 0.5 || set.models == nil {
    return false
  }
  lamps := 0
  for lamp in stage.lights {
    lamps += 1 if lamp.shadow > 0.5 else 0
  }
  if lamps == 0 {
    return false
  }
  things := make([dynamic]gpu.Ray_Thing, 0, len(stage.instances), context.temp_allocator)
  data := make([dynamic]Ray_Data, 0, len(stage.instances), context.temp_allocator)
  bent, vertices := 0, 0
  for bending in ([?]bool{true, false}) {
    for &instance in stage.instances {
      mesh := &set.meshes[instance.mesh]
      if ray_is_bent(set, &instance) != bending ||
         mesh.index_count == 0 ||
         !ray_is_stopped(&instance) {
        continue
      }
      thing := gpu.Ray_Thing {
        rows = instance.rows,
        mask = 1,
        mesh = instance.mesh,
      }
      if bending {
        thing.bent = set.vertices[instance.mesh]
        thing.place = vertices
        vertices += thing.bent
        bent += 1
      }
      append(&things, thing)
      append(
        &data,
        Ray_Data {
          rows = thing.rows,
          params = {instance.id, instance.phase, instance.custom, 0},
          shape = {mesh.first_index, mesh.first_vertex, u32(thing.place), u32(thing.bent)},
        },
      )
    }
  }
  gpu.TimePass(commands, "Rays build")
  pass.ready = gpu.ray_scene_build(
    commands,
    pass.scene,
    {
      models = set.models,
      things = things[:],
      data = slice.to_bytes(data[:]),
      frame = slice.bytes_from_ptr(frame, size_of(Frame_Data)),
      bend = pass.bend,
      bent = bent,
      vertices = vertices,
    },
  )
  return pass.ready
}

@(private = "file")
ray_is_bent :: proc(set: ^Ray_Models, instance: ^shared.Instance) -> bool {
  return set.bends[instance.mesh] || instance.custom >= shared.CLOTH_CUSTOM
}

@(private = "file")
ray_is_stopped :: proc(instance: ^shared.Instance) -> bool {
  open := shared.Instance_Flags {
    .No_Shadow,
    .Billboard,
    .Only_Rain,
    .Blended,
    .Glowing,
    .Outlined,
    .Ghostly,
  }
  return instance.flags & open == {}
}

@(private)
rays_draw :: proc(
  pass: ^Rays_Pass,
  commands: ^sdl.GPUCommandBuffer,
  set: ^Ray_Models,
  screen: []sdl.GPUTextureSamplerBinding,
  tiles, output: ^sdl.GPUTexture,
  size: [2]int,
  frame: ^Frame_Data,
) {
  textures: [RAY_TEXTURES]^sdl.GPUTexture
  for binding, slot in screen {
    textures[slot] = binding.texture
  }
  textures[TILES_SLOT] = tiles
  gpu.ray_dispatch(
    commands,
    pass.lamps,
    pass.scene,
    set.models,
    {
      frame = slice.bytes_from_ptr(frame, size_of(Frame_Data)),
      textures = textures[:],
      output = output,
      threads = size,
    },
  )
}

@(private)
target_clear :: proc(commands: ^sdl.GPUCommandBuffer, texture: ^sdl.GPUTexture) {
  target := sdl.GPUColorTargetInfo {
    texture  = texture,
    load_op  = .CLEAR,
    store_op = .STORE,
    cycle    = true,
  }
  gpu.EndRenderPass(gpu.BeginRenderPass(commands, &target, 1, nil))
}

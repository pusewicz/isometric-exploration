package passes

import "core:math/linalg"
import "core:slice"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"

@(private)
RAY_TEXTURES :: 14
@(private = "file")
WHOLE_SLOT :: 13
@(private = "file")
IDENTITY_DEPTH :: 0.001

@(private = "file")
Ray_Use :: enum u32 {
  Casts,
  Shows,
  Hides,
}

@(private = "file")
Ray_Uses :: bit_set[Ray_Use;u32]

@(private = "file")
Ray_Data :: struct {
  rows:   [3][4]f32,
  tint:   [4]f32,
  params: [4]f32,
  shape:  [4]u32,
}

@(private)
Ray_Models :: struct {
  models:   ^gpu.Ray_Models,
  meshes:   [dynamic; MAX_MESHES]gpu.Ray_Mesh,
  vertices: [dynamic; MAX_MESHES]int,
  bends:    [dynamic; MAX_MESHES]bool,
  ground:   [dynamic; MAX_MESHES]bool,
}

@(private)
Rays_Pass :: struct {
  on:        bool,
  ready:     bool,
  scene:     ^gpu.Ray_Scene,
  bend:      ^gpu.Ray_Pipeline,
  occlusion: ^gpu.Ray_Pipeline,
  whole:     ^gpu.Ray_Pipeline,
  edges:     ^gpu.Ray_Pipeline,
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
  {"fire_texture", .Smooth},
  {"whole_texture", .Nearest},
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
  pass.occlusion = gpu.ray_pipeline_create(RAYS_OCCLUSION, names[:])
  pass.whole = gpu.ray_pipeline_create(RAYS_WHOLE, names[:])
  pass.edges = gpu.ray_pipeline_create(RAYS_EDGES, names[:])
  if pass.bend == nil || pass.occlusion == nil || pass.whole == nil || pass.edges == nil {
    rays_pass_destroy(pass)
  }
  return true
}

@(private)
rays_pass_destroy :: proc(pass: ^Rays_Pass) {
  gpu.ray_scene_destroy(pass.scene)
  for pipeline in ([?]^gpu.Ray_Pipeline{pass.bend, pass.occlusion, pass.whole, pass.edges}) {
    gpu.ray_pipeline_destroy(pipeline)
  }
  pass^ = {}
}

@(private)
ray_models_load :: proc(set: ^Ray_Models, pack: ^shared.Pack, materials: []shared.Material) {
  kinds: [shared.MAX_MATERIALS]shared.Material_Kind
  for &name, index in pack.materials {
    if place, found := shared.material_named(materials, shared.pack_text(&name), index); found {
      kinds[index] = materials[place].kind
    }
  }
  indices := slice.reinterpret([]u32le, pack.indices)
  for mesh in pack.meshes {
    first, count := int(mesh.first_index), int(mesh.index_count)
    solid, bends, ground := true, false, true
    last := 0
    for index in indices[first:][:count] {
      last = max(last, int(index))
      vertex := &pack.vertices[int(mesh.first_vertex) + int(index)]
      kind := kinds[vertex.material]
      solid &= kind != .Cutout && kind != .Flame
      ground &= kind == .Ground
      bends |= vertex.bend > 0
    }
    append(&set.meshes, gpu.Ray_Mesh{u32(first), u32(count), u32(mesh.first_vertex), solid})
    append(&set.vertices, last + 1)
    append(&set.bends, bends)
    append(&set.ground, ground)
  }
  set.models = gpu.ray_models_create(
    {
      vertices = slice.to_bytes(pack.vertices),
      stride = size_of(shared.Pack_Vertex),
      indices = pack.indices,
      meshes = set.meshes[:],
    },
  )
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
  things := make([dynamic]gpu.Ray_Thing, context.temp_allocator)
  data := make([dynamic]Ray_Data, context.temp_allocator)
  bent, vertices := 0, 0
  for bending in ([?]bool{true, false}) {
    for &instance in stage.instances {
      mesh := &set.meshes[instance.mesh]
      if ray_is_bent(set, &instance) != bending || mesh.index_count == 0 {
        continue
      }
      uses := ray_uses(set, &instance)
      if uses == {} {
        continue
      }
      thing := gpu.Ray_Thing {
        rows = instance.rows,
        mask = transmute(u32)uses,
        mesh = instance.mesh,
      }
      if .Billboard in instance.flags {
        thing.rows = billboard_rows(&instance, frame)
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
          tint = instance.tint,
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
ray_uses :: proc(set: ^Ray_Models, instance: ^shared.Instance) -> (uses: Ray_Uses) {
  if instance.flags & {.Only_Rain, .Blended, .Glowing, .Outlined, .Ghostly} != {} {
    return {}
  }
  if .Only_Shadow not_in instance.flags {
    uses += {.Shows}
  }
  if .No_Shadow not_in instance.flags {
    uses += {.Casts, .Hides}
  }
  if set.ground[instance.mesh] {
    uses += {.Hides}
  }
  return uses
}

@(private = "file")
billboard_rows :: proc(instance: ^shared.Instance, frame: ^Frame_Data) -> (rows: [3][4]f32) {
  right := linalg.normalize(frame.axis_x.xyz)
  away := [3]f32{-right.z, 0, right.x} * IDENTITY_DEPTH
  for &row, axis in rows {
    row = {
      right[axis] * instance.rows[0].x,
      right[axis] * instance.rows[0].y,
      away[axis],
      instance.rows[axis].w,
    }
  }
  rows[1].y += instance.rows[1].y
  return rows
}

@(private)
Ray_Step :: enum {
  Occlusion,
  Whole,
  Edges,
}

@(private)
rays_draw :: proc(
  pass: ^Rays_Pass,
  commands: ^sdl.GPUCommandBuffer,
  set: ^Ray_Models,
  step: Ray_Step,
  screen: []sdl.GPUTextureSamplerBinding,
  scene: []sdl.GPUTextureSamplerBinding,
  whole, output: ^sdl.GPUTexture,
  size: [2]int,
  frame: ^Frame_Data,
) {
  textures: [RAY_TEXTURES]^sdl.GPUTexture
  for binding, slot in screen {
    textures[slot] = binding.texture
  }
  for binding, slot in scene[:2] {
    textures[len(screen) + slot] = binding.texture
  }
  textures[WHOLE_SLOT] = whole
  pipelines := [Ray_Step]^gpu.Ray_Pipeline {
    .Occlusion = pass.occlusion,
    .Whole     = pass.whole,
    .Edges     = pass.edges,
  }
  gpu.ray_dispatch(
    commands,
    pipelines[step],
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

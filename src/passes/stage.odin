package passes

import "core:slice"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"
import "engine:renderer"

@(private = "file")
LIT_FORMAT :: sdl.GPUTextureFormat.R16G16B16A16_FLOAT
@(private = "file")
NORMAL_FORMAT :: sdl.GPUTextureFormat.R16G16B16A16_FLOAT
@(private = "file")
DISTANCE_FORMAT :: sdl.GPUTextureFormat.R32_FLOAT
@(private = "file")
OCCLUSION_FORMAT :: sdl.GPUTextureFormat.R16G16_FLOAT
@(private = "file")
DEPTH_FORMAT :: sdl.GPUTextureFormat.D32_FLOAT
@(private = "file")
SCREEN_TEXTURES :: 11
@(private = "file")
SCENE_TEXTURES :: 3
@(private = "file")
MATERIAL_SLOT :: 3
@(private = "file")
DISTANCE_SLOT :: 4
@(private = "file")
SHADOW_SLOT :: 5
@(private = "file")
OCCLUSION_SLOT :: 6
@(private = "file")
MIST_SLOT :: 7
@(private = "file")
RAIN_SLOT :: 8
@(private = "file")
PALETTE_SLOT :: 9
@(private = "file")
SWEPT_SLOT :: 10
@(private = "file")
SURFACE_SLOT :: 11
@(private = "file")
LIGHT_TEXTURES :: SCREEN_TEXTURES + 1
@(private = "file")
PALETTE_TABLE_SIZE :: 512

@(private = "file", rodata)
OUTLINE_REACH := [2]f32{2.2, 2.0}

@(private = "file")
Targets :: struct {
  size:      [2]int,
  mirror:    ^sdl.GPUTexture,
  native:    [2]int,
  depth:     ^sdl.GPUTexture,
  occlusion: ^sdl.GPUTexture,
  lamps:     ^sdl.GPUTexture,
  whole:     ^sdl.GPUTexture,
  lit:       ^sdl.GPUTexture,
  finished:  ^sdl.GPUTexture,
  layers:    [2]Layers,
  kept:      bool,
}

@(private = "file")
Layers :: struct {
  albedo:   ^sdl.GPUTexture,
  normal:   ^sdl.GPUTexture,
  material: ^sdl.GPUTexture,
  distance: ^sdl.GPUTexture,
  lit:      ^sdl.GPUTexture,
}

@(private = "file")
Map_Views :: struct {
  sun:       matrix[4, 4]f32,
  rain:      matrix[4, 4]f32,
  sweep:     [3]f32,
  plan:      [4]i32,
  has_rain:  bool,
  has_sweep: bool,
}

Stage_Pass :: struct {
  scene_pipelines:  [shared.Scene_Id]^sdl.GPUGraphicsPipeline,
  shadow_pipelines: [shared.Scene_Id]^sdl.GPUGraphicsPipeline,
  opening:          [shared.Scene_Id]^sdl.GPUGraphicsPipeline,
  hidden:           [shared.Scene_Id]^sdl.GPUGraphicsPipeline,
  ghost:            [shared.Scene_Id]^sdl.GPUGraphicsPipeline,
  cover:            ^sdl.GPUGraphicsPipeline,
  haunt:            ^sdl.GPUGraphicsPipeline,
  outline:          ^sdl.GPUGraphicsPipeline,
  occlusion:        ^sdl.GPUGraphicsPipeline,
  light:            ^sdl.GPUGraphicsPipeline,
  light_whole:      ^sdl.GPUGraphicsPipeline,
  light_spread:     ^sdl.GPUGraphicsPipeline,
  light_edges:      ^sdl.GPUGraphicsPipeline,
  rain:             ^sdl.GPUGraphicsPipeline,
  dust:             ^sdl.GPUGraphicsPipeline,
  puffs:            ^sdl.GPUGraphicsPipeline,
  blood:            ^sdl.GPUGraphicsPipeline,
  fireflies:        ^sdl.GPUGraphicsPipeline,
  palette:          ^sdl.GPUGraphicsPipeline,
  finish:           ^sdl.GPUGraphicsPipeline,
  present:          ^sdl.GPUGraphicsPipeline,
  copy:             ^sdl.GPUGraphicsPipeline,
  nearest:          ^sdl.GPUSampler,
  repeat:           ^sdl.GPUSampler,
  empty:            ^sdl.GPUTexture,
  shadow:           Height_Map,
  rain_map:         Height_Map,
  instances:        renderer.Stream,
  tweened:          [MAX_MESHES]bool,
  counts:           [MAX_MESHES]u32,
  firsts:           [MAX_MESHES]u32,
  cuts:             [MAX_MESHES]u32,
  casters:          [MAX_MESHES]u32,
  caster_firsts:    [MAX_MESHES]u32,
  shelters:         [MAX_MESHES]u32,
  blended:          [MAX_MESHES]u32,
  blended_firsts:   [MAX_MESHES]u32,
  glowing:          [MAX_MESHES]u32,
  glowing_firsts:   [MAX_MESHES]u32,
  outlined:         [MAX_MESHES]u32,
  outlined_firsts:  [MAX_MESHES]u32,
  ghostly:          [MAX_MESHES]u32,
  ghostly_firsts:   [MAX_MESHES]u32,
  spilled:          [MAX_MESHES]u32,
  spilled_firsts:   [MAX_MESHES]u32,
  models:           [shared.Scene_Id]Model_Set,
  targets:          Targets,
  layer:            int,
  still:            Still,
  shown:            Frame_Data,
  drawn:            Frame_Data,
  mirrored:         bool,
  maps:             Map_Views,
  mist:             Cell_Map,
  gas:              Cell_Map,
  tracks:           Cell_Map,
  sweep:            Sweep_Pass,
  rays:             Rays_Pass,
  fire:             ^sdl.GPUTexture,
  smooth:           ^sdl.GPUSampler,
  palette_table:    Palette_Table,
}

@(private = "file")
Palette_Table :: struct {
  texture: ^sdl.GPUTexture,
  first:   int,
  colors:  [dynamic; shared.MAX_PALETTE][3]u8,
}

@(private = "file")
Height_Map :: struct {
  size:    int,
  nearest: ^sdl.GPUTexture,
  depth:   ^sdl.GPUTexture,
}

@(private = "file")
Instance_Data :: struct {
  rows:   [3][4]f32,
  tint:   [4]f32,
  params: [4]f32,
  flags:  u32,
}

stage_pass_init :: proc(pass: ^Stage_Pass, base: ^renderer.Renderer) -> bool {
  size := shared.MAX_INSTANCES * size_of(Instance_Data)
  pass.instances = renderer.stream_create(base, {.VERTEX}, size) or_return
  pass.nearest = sampler_create(base, .NEAREST, .CLAMP_TO_EDGE) or_return
  pass.repeat = sampler_create(base, .LINEAR, .REPEAT) or_return
  cell_map_init(&pass.mist, base, shared.MIST_SIZE) or_return
  cell_map_init(&pass.gas, base, shared.GAS_SIDE) or_return
  cell_map_init(&pass.tracks, base, shared.TRACK_SIZE) or_return
  sweep_pass_init(&pass.sweep, base) or_return
  pass.smooth = sampler_create(base, .LINEAR, .CLAMP_TO_EDGE) or_return
  pass.empty = renderer.texture_create(base, {1, 1}, {.SAMPLER, .COLOR_TARGET}) or_return
  height_map_create(&pass.shadow, base, SHADOW_SIZE) or_return
  height_map_create(&pass.rain_map, base, RAIN_MAP_SIZE) or_return
  for &pipeline, scene in pass.scene_pipelines {
    formats := [?]sdl.GPUTextureFormat {
      renderer.PICTURE_FORMAT,
      NORMAL_FORMAT,
      renderer.PICTURE_FORMAT,
      DISTANCE_FORMAT,
    }
    pipeline = surface_pipeline(
      base,
      SCENE_VERTEX[scene],
      SCENE_FRAGMENT[scene],
      formats[:],
    ) or_return
  }
  for &pipeline, scene in pass.shadow_pipelines {
    formats := [?]sdl.GPUTextureFormat{DISTANCE_FORMAT}
    pipeline = surface_pipeline(
      base,
      SCENE_VERTEX[scene],
      SHADOW_FRAGMENT[scene],
      formats[:],
    ) or_return
  }
  for &pipeline, scene in pass.opening {
    pipeline = solid_pipeline(
      base,
      SCENE_VERTEX[scene],
      {
        code = OPENING_FRAGMENT[scene],
        samplers = SCREEN_TEXTURES + SCENE_TEXTURES,
        uniform_buffers = 1,
        slots = {
          arrays = {SURFACE_SLOT},
          linear = {MIST_SLOT, SWEPT_SLOT, SURFACE_SLOT, SURFACE_SLOT + 1},
        },
      },
      {LIT_FORMAT},
    ) or_return
  }
  for &pipeline, scene in pass.ghost {
    pipeline = solid_pipeline(
      base,
      SCENE_VERTEX[scene],
      {
        code = GHOST_FRAGMENT,
        samplers = SCREEN_TEXTURES,
        uniform_buffers = 1,
        slots = {linear = {MIST_SLOT, SWEPT_SLOT}},
      },
      {LIT_FORMAT},
    ) or_return
  }
  for &pipeline, scene in pass.hidden {
    pipeline = solid_pipeline(
      base,
      SCENE_VERTEX[scene],
      {
        code = HIDDEN_FRAGMENT,
        samplers = SCREEN_TEXTURES,
        uniform_buffers = 1,
        slots = {linear = {MIST_SLOT, SWEPT_SLOT}},
      },
      {LIT_FORMAT},
    ) or_return
  }
  pass.cover = screen_pipeline(base, COVER_FRAGMENT, LIT_FORMAT, blend = .Cover) or_return
  pass.haunt = screen_pipeline(base, HAUNT_FRAGMENT, LIT_FORMAT, blend = .Mark) or_return
  pass.outline = screen_pipeline(base, OUTLINE_FRAGMENT, LIT_FORMAT, blend = .Cover) or_return
  pass.occlusion = screen_pipeline(base, OCCLUSION_FRAGMENT, OCCLUSION_FORMAT) or_return
  pass.light = screen_pipeline(
    base,
    LIGHT_FRAGMENT,
    LIT_FORMAT,
    textures = LIGHT_TEXTURES,
  ) or_return
  pass.light_whole = screen_pipeline(
    base,
    LIGHT_WHOLE_FRAGMENT,
    LIT_FORMAT,
    textures = LIGHT_TEXTURES,
  ) or_return
  pass.light_spread = screen_pipeline(base, LIGHT_SPREAD_FRAGMENT, LIT_FORMAT, true) or_return
  pass.light_edges = screen_pipeline(
    base,
    LIGHT_FRAGMENT,
    LIT_FORMAT,
    true,
    textures = LIGHT_TEXTURES,
  ) or_return
  pass.rain = particle_pipeline(base, RAIN_VERTEX, RAIN_FRAGMENT) or_return
  pass.dust = particle_pipeline(base, DUST_VERTEX, DUST_FRAGMENT) or_return
  pass.puffs = particle_pipeline(
    base,
    PUFF_VERTEX,
    PUFF_FRAGMENT,
    surface_input(),
    .Cover,
  ) or_return
  pass.blood = particle_pipeline(
    base,
    BLOOD_VERTEX,
    BLOOD_FRAGMENT,
    surface_input(),
    .Stain,
  ) or_return
  pass.fireflies = particle_pipeline(
    base,
    FIREFLY_VERTEX,
    FIREFLY_FRAGMENT,
    surface_input(),
    .Add,
  ) or_return
  pass.palette = screen_pipeline(base, PALETTE_FRAGMENT, renderer.PICTURE_FORMAT) or_return
  table_size := [2]int{PALETTE_TABLE_SIZE, PALETTE_TABLE_SIZE}
  usage := sdl.GPUTextureUsageFlags{.SAMPLER, .COLOR_TARGET}
  pass.palette_table.texture = renderer.texture_create(base, table_size, usage) or_return
  pass.finish = screen_pipeline(base, FINISH_FRAGMENT, renderer.PICTURE_FORMAT) or_return
  pass.copy = screen_pipeline(base, COPY_FRAGMENT, LIT_FORMAT) or_return
  pass.present = screen_pipeline(base, PRESENT_FRAGMENT, renderer.PICTURE_FORMAT) or_return
  return true
}

@(private = "file")
height_map_create :: proc(target: ^Height_Map, base: ^renderer.Renderer, size: int) -> bool {
  if target.size == size {
    return true
  }
  height_map_destroy(target, base)
  target.size = size
  extent := [2]int{size, size}
  usage := sdl.GPUTextureUsageFlags{.SAMPLER, .COLOR_TARGET}
  target.nearest = renderer.texture_create(base, extent, usage, DISTANCE_FORMAT) or_return
  target.depth = renderer.texture_create(
    base,
    extent,
    {.DEPTH_STENCIL_TARGET},
    DEPTH_FORMAT,
  ) or_return
  return true
}

@(private = "file")
height_map_destroy :: proc(target: ^Height_Map, base: ^renderer.Renderer) {
  gpu.ReleaseTexture(base.device, target.nearest)
  gpu.ReleaseTexture(base.device, target.depth)
}

stage_pass_load :: proc(
  pass: ^Stage_Pass,
  base: ^renderer.Renderer,
  assets: ^[shared.Scene_Id]shared.Scene_Assets,
  fire: []u8,
) -> bool {
  stage_pass_forget(pass)
  loaded := renderer.texture_load(base, fire) or_return
  gpu.ReleaseTexture(base.device, pass.fire)
  pass.fire = loaded
  for scene in shared.Scene_Id {
    if len(assets[scene].models) > 0 {
      model_set_load(&pass.models[scene], base, assets[scene], pass.rays.on) or_return
    }
  }
  return true
}

stage_pass_load_scene :: proc(
  pass: ^Stage_Pass,
  base: ^renderer.Renderer,
  scene: shared.Scene_Id,
  assets: shared.Scene_Assets,
) -> bool {
  stage_pass_forget(pass)
  return model_set_load(&pass.models[scene], base, assets, pass.rays.on)
}

stage_pass_forget :: proc(pass: ^Stage_Pass) {
  pass.still = {}
  pass.maps = {}
  pass.layer = 0
}

stage_pass_load_part :: proc(
  pass: ^Stage_Pass,
  base: ^renderer.Renderer,
  scene: shared.Scene_Id,
  part: shared.Model_Part,
  assets: shared.Scene_Assets,
) -> bool {
  return model_part_load(&pass.models[scene], base, assets, part)
}

stage_pass_ready :: proc(pass: ^Stage_Pass, scene: shared.Scene_Id) -> bool {
  pipelines := [?]^sdl.GPUGraphicsPipeline {
    pass.scene_pipelines[scene],
    pass.shadow_pipelines[scene],
    pass.opening[scene],
    pass.hidden[scene],
    pass.ghost[scene],
    pass.cover,
    pass.haunt,
    pass.outline,
    pass.occlusion,
    pass.light,
    pass.light_whole,
    pass.light_spread,
    pass.light_edges,
    pass.rain,
    pass.dust,
    pass.puffs,
    pass.blood,
    pass.fireflies,
    pass.palette,
    pass.finish,
    pass.present,
    pass.copy,
  }
  ready := sweep_pass_ready(&pass.sweep)
  for pipeline in pipelines {
    ready &= gpu.PipelineReady(pipeline)
  }
  return ready
}

stage_pass_destroy :: proc(pass: ^Stage_Pass, base: ^renderer.Renderer) {
  for scene in shared.Scene_Id {
    model_set_destroy(&pass.models[scene], base)
    gpu.ReleaseGraphicsPipeline(base.device, pass.scene_pipelines[scene])
    gpu.ReleaseGraphicsPipeline(base.device, pass.shadow_pipelines[scene])
    gpu.ReleaseGraphicsPipeline(base.device, pass.opening[scene])
    gpu.ReleaseGraphicsPipeline(base.device, pass.hidden[scene])
    gpu.ReleaseGraphicsPipeline(base.device, pass.ghost[scene])
  }
  for pipeline in ([?]^sdl.GPUGraphicsPipeline{pass.cover, pass.haunt, pass.outline, pass.occlusion, pass.light, pass.light_whole, pass.light_spread, pass.light_edges, pass.rain, pass.dust, pass.puffs, pass.blood, pass.fireflies, pass.palette, pass.finish, pass.present, pass.copy}) {
    gpu.ReleaseGraphicsPipeline(base.device, pipeline)
  }
  for sampler in ([?]^sdl.GPUSampler{pass.nearest, pass.repeat, pass.smooth}) {
    gpu.ReleaseSampler(base.device, sampler)
  }
  gpu.ReleaseTexture(base.device, pass.empty)
  gpu.ReleaseTexture(base.device, pass.palette_table.texture)
  cell_map_destroy(&pass.mist, base)
  cell_map_destroy(&pass.gas, base)
  cell_map_destroy(&pass.tracks, base)
  sweep_pass_destroy(&pass.sweep, base)
  rays_pass_destroy(&pass.rays)
  gpu.ReleaseTexture(base.device, pass.fire)
  height_map_destroy(&pass.shadow, base)
  height_map_destroy(&pass.rain_map, base)
  targets_destroy(&pass.targets, base)
  renderer.stream_destroy(base, &pass.instances)
}

stage_pass_draw :: proc(
  pass: ^Stage_Pass,
  base: ^renderer.Renderer,
  commands: ^sdl.GPUCommandBuffer,
  output: ^sdl.GPUTexture,
  output_size: [2]int,
  stage: ^shared.Stage,
) -> bool {
  grid := shared.stage_grid(output_size, stage.resolution)
  seen := grid.visible
  corner := shared.grid_corner(grid, stage.center)
  margin := still_margin(grid)
  kept := stage.potato && !stage.turned
  if kept {
    grid.visible += 2 * margin
  }
  resized := targets_resize(
    &pass.targets,
    base,
    commands,
    grid.visible,
    stage.samples,
    stage.potato,
    pass.rays.on && !stage.potato,
  ) or_return
  if resized {
    stage_pass_forget(pass)
  }
  shadow_size := POTATO_SHADOW_SIZE if stage.potato else SHADOW_SIZE
  height_map_create(&pass.shadow, base, shadow_size) or_return
  upload_instances(pass, base, commands, stage) or_return
  if stage.mist.amount > 0 {
    cell_map_upload(&pass.mist, base, commands, stage.mist.cells[:]) or_return
  }
  if stage.gas.power > 0 {
    cell_map_upload(&pass.gas, base, commands, stage.gas.cells[:]) or_return
  }
  if stage.tracks.power > 0 {
    prints := slice.reinterpret([][4]u8, stage.tracks.prints[:])
    cell_map_upload(&pass.tracks, base, commands, prints) or_return
  }
  view := still_view(stage, corner, margin, pass.models[stage.scene].parts)
  plan := still_plan(&pass.still, &view, !kept)
  if plan.starts {
    frame_data(&pass.drawn, stage, grid, output_size, f32(shadow_size), plan.lead)
  }
  if plan.steps != {} {
    draw_still(pass, commands, stage, plan)
  }
  frame := pass.shown
  now: Frame_Data
  frame_data(&now, stage, grid, output_size, f32(shadow_size), pass.still.anchor - corner)
  frame_data_follow(&frame, &now)
  maps_use(&pass.maps, &frame)
  targets := &pass.targets
  lit := targets.layers[pass.layer].lit
  textures := screen_textures(pass, lit)
  if kept {
    gpu.TimePass(commands, "Copy")
    draw_screen(pass, commands, pass.copy, targets.lit, textures[:], &frame)
    lit = targets.lit
  }
  textures = screen_textures(pass, pass.empty)
  draw_blended(pass, commands, stage, lit, textures[:], &frame)
  if stage.dust > 0 {
    gpu.TimePass(commands, "Dust")
    count := frame.dust_counts.x + frame.dust_counts.y
    draw_particles(pass, commands, pass.dust, lit, count, textures[:], &frame)
  }
  if rain_is_drawn(&stage.rain) && pass.maps.has_rain {
    gpu.TimePass(commands, "Rain")
    count := frame.rain_counts.x + frame.rain_counts.y + frame.rain_counts.z
    draw_particles(pass, commands, pass.rain, lit, count, textures[:], &frame)
  }
  if !kept {
    draw_outline(pass, commands, stage, &frame)
  }
  draw_palette_table(pass, commands, stage, &frame)
  textures = screen_textures(pass, lit)
  gpu.TimePass(commands, "Finish")
  draw_screen(pass, commands, pass.finish, targets.finished, textures[:], &frame)
  textures = screen_textures(pass, targets.finished)
  frame.eye.xy = 0
  if kept {
    middle := [2]f32{f32(seen.x / 2), f32(seen.y / 2)}
    frame.eye.xy = corner - middle - frame.grid.xy
  }
  gpu.TimePass(commands, "Present")
  draw_screen(pass, commands, pass.present, output, textures[:], &frame)
  return true
}

@(private = "file")
draw_still :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  plan: Still_Plan,
) {
  shown := pass.layer
  pass.layer = 1 - shown if pass.targets.kept else 0
  models := &pass.models[stage.scene]
  rays := !stage.potato && rays_build(&pass.rays, commands, &models.rays, stage, &pass.drawn)
  if .Surfaces in plan.steps {
    draw_sun_map(pass, commands, stage)
    if plan.whole || rain_is_drawn(&stage.rain) != pass.maps.has_rain {
      draw_rain_map(pass, commands, stage)
    }
    if plan.whole || (stage.sweep.power > 0) != pass.maps.has_sweep {
      draw_sweep(pass, commands, stage)
    }
    draw_scene(pass, commands, stage)
  }
  frame := pass.drawn
  maps_use(&pass.maps, &frame)
  mirror := pass.targets.mirror if pass.mirrored else pass.empty
  textures := screen_textures(pass, mirror)
  if rays {
    gpu.TimePass(commands, "Lamp rays")
    rays_draw(
      &pass.rays,
      commands,
      &models.rays,
      textures[:],
      models.tiles,
      pass.targets.lamps,
      pass.targets.native,
      &frame,
    )
  }
  lit := light_textures(pass, mirror, pass.targets.lamps if rays else pass.empty)
  if .Light in plan.steps {
    gpu.TimePass(commands, "Light")
    draw_screen(pass, commands, pass.light_whole, pass.targets.whole, lit[:], &frame)
  }
  if .Edges in plan.steps {
    gpu.TimePass(commands, "Light edges")
    draw_edges(pass, commands, lit[:], &frame)
    draw_blood(pass, commands, stage, &frame)
    draw_opening(pass, commands, stage, &frame)
    draw_ghost(pass, commands, stage, &frame)
    if stage.potato && !stage.turned {
      draw_outline(pass, commands, stage, &frame)
    }
    pass.shown = pass.drawn
    shown = pass.layer
  }
  if !plan.whole {
    if .Rain_Map in plan.steps {
      draw_rain_map(pass, commands, stage)
    }
    if .Sweep in plan.steps {
      draw_sweep(pass, commands, stage)
    }
  }
  pass.layer = shown
}

@(private = "file")
maps_use :: proc(maps: ^Map_Views, frame: ^Frame_Data) {
  frame.sun_projection = maps.sun
  if maps.has_rain {
    frame.rain_projection = maps.rain
  }
  if maps.has_sweep {
    frame.sweep.xyz = maps.sweep
    frame.sweep_plan = maps.plan
  }
}

@(private = "file")
draw_sun_map :: proc(pass: ^Stage_Pass, commands: ^sdl.GPUCommandBuffer, stage: ^shared.Stage) {
  frame := &pass.drawn
  pass.maps.sun = frame.sun_projection
  if .Shadows not_in stage.features {
    return
  }
  from_sun := frame_data_from(frame, frame.sun_projection)
  gpu.TimePass(commands, "Shadow")
  draw_height_map(pass, commands, stage, &pass.shadow, &from_sun, &pass.casters)
}

@(private = "file")
draw_rain_map :: proc(pass: ^Stage_Pass, commands: ^sdl.GPUCommandBuffer, stage: ^shared.Stage) {
  frame := &pass.drawn
  pass.maps.has_rain = rain_is_drawn(&stage.rain) && frame.rain.w > 0
  if !pass.maps.has_rain {
    return
  }
  pass.maps.rain = frame.rain_projection
  from_rain := frame_data_from(frame, frame.rain_projection)
  gpu.TimePass(commands, "Rain map")
  draw_height_map(pass, commands, stage, &pass.rain_map, &from_rain, &pass.shelters)
}

@(private = "file")
draw_sweep :: proc(pass: ^Stage_Pass, commands: ^sdl.GPUCommandBuffer, stage: ^shared.Stage) {
  frame := pass.drawn
  pass.maps.has_sweep = frame.sweep.w > 0
  if !pass.maps.has_sweep {
    return
  }
  pass.maps.sweep = frame.sweep.xyz
  pass.maps.plan = frame.sweep_plan
  frame.sun_projection = pass.maps.sun
  plan := pass.models[stage.scene].plan.texture
  sweep_pass_draw(&pass.sweep, commands, plan, pass.shadow.nearest, &frame)
}

@(private = "file")
draw_scene :: proc(pass: ^Stage_Pass, commands: ^sdl.GPUCommandBuffer, stage: ^shared.Stage) {
  frame := pass.drawn
  maps_use(&pass.maps, &frame)
  targets := &pass.targets
  layers := &targets.layers[pass.layer]
  colors := [?]sdl.GPUColorTargetInfo {
    {texture = layers.albedo, load_op = .CLEAR, store_op = .STORE, cycle = true},
    {texture = layers.normal, load_op = .CLEAR, store_op = .STORE, cycle = true},
    {texture = layers.material, load_op = .CLEAR, store_op = .STORE, cycle = true},
    {
      texture = layers.distance,
      load_op = .CLEAR,
      store_op = .STORE,
      cycle = true,
      clear_color = {FAR_DEPTH, 0, 0, 0},
    },
  }
  pass.mirrored = false
  if stage.water.on {
    if area, visible := water_area(&frame, &stage.water, targets.size); visible {
      mirrored := frame_data_mirrored(&frame, &stage.water)
      gpu.TimePass(commands, "Mirror")
      draw_surfaces(
        pass,
        commands,
        stage,
        &mirrored,
        pass.scene_pipelines[stage.scene],
        colors[:],
        targets.depth,
        &pass.counts,
        &pass.firsts,
        area,
      )
      textures := light_textures(pass, pass.empty, pass.empty)
      gpu.TimePass(commands, "Mirror light")
      draw_screen(pass, commands, pass.light, targets.mirror, textures[:], &mirrored, area)
      draw_blended(
        pass,
        commands,
        stage,
        targets.mirror,
        textures[:SCREEN_TEXTURES],
        &mirrored,
        area,
      )
      pass.mirrored = true
    }
  }
  gpu.TimePass(commands, "Scene")
  draw_surfaces(
    pass,
    commands,
    stage,
    &frame,
    pass.scene_pipelines[stage.scene],
    colors[:],
    targets.depth,
    &pass.counts,
    &pass.firsts,
  )
  if .Occlusion in stage.features {
    textures := screen_textures(pass, pass.empty)
    textures[OCCLUSION_SLOT].texture = pass.empty
    gpu.TimePass(commands, "Occlusion")
    draw_screen(pass, commands, pass.occlusion, targets.occlusion, textures[:], &frame)
  }
}

@(private = "file")
draw_palette_table :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) {
  table := &pass.palette_table
  colors := stage.palette[stage.palette_fixed:]
  if len(colors) == 0 ||
     (table.first == stage.palette_fixed && slice.equal(table.colors[:], colors)) {
    return
  }
  table.first = stage.palette_fixed
  clear(&table.colors)
  append(&table.colors, ..colors)
  textures := screen_textures(pass, pass.empty)
  textures[PALETTE_SLOT].texture = pass.empty
  gpu.TimePass(commands, "Palette")
  draw_screen(pass, commands, pass.palette, table.texture, textures[:], frame)
}

@(private = "file")
draw_height_map :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  target: ^Height_Map,
  frame: ^Frame_Data,
  counts: ^[MAX_MESHES]u32,
) {
  colors := [?]sdl.GPUColorTargetInfo {
    {
      texture = target.nearest,
      load_op = .CLEAR,
      store_op = .STORE,
      cycle = true,
      clear_color = {1, 0, 0, 0},
    },
  }
  draw_surfaces(
    pass,
    commands,
    stage,
    frame,
    pass.shadow_pipelines[stage.scene],
    colors[:],
    target.depth,
    counts,
    &pass.caster_firsts,
  )
}

@(private = "file")
draw_surfaces :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
  pipeline: ^sdl.GPUGraphicsPipeline,
  colors: []sdl.GPUColorTargetInfo,
  depth: ^sdl.GPUTexture,
  counts, firsts: ^[MAX_MESHES]u32,
  area: Maybe(sdl.Rect) = nil,
) {
  models := &pass.models[stage.scene]
  depth_info := sdl.GPUDepthStencilTargetInfo {
    texture          = depth,
    clear_depth      = 1,
    load_op          = .CLEAR,
    store_op         = .DONT_CARE,
    stencil_load_op  = .DONT_CARE,
    stencil_store_op = .DONT_CARE,
    cycle            = true,
  }
  gpu.PushVertexUniformData(commands, 0, frame, size_of(Frame_Data))
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, raw_data(colors), u32(len(colors)), &depth_info)
  gpu.BindGraphicsPipeline(render, pipeline)
  if area, limited := area.?; limited {
    gpu.SetScissor(render, area)
  }
  textures := scene_textures(pass, stage.scene)
  gpu.BindFragmentSamplers(render, 0, raw_data(textures[:]), len(textures))
  draw_meshes(pass, render, models, counts, firsts)
  gpu.EndRenderPass(render)
}

@(private = "file")
scene_textures :: proc(
  pass: ^Stage_Pass,
  scene: shared.Scene_Id,
) -> [SCENE_TEXTURES]sdl.GPUTextureSamplerBinding {
  return {
    {texture = pass.models[scene].tiles, sampler = pass.repeat},
    {texture = pass.fire, sampler = pass.smooth},
    {texture = pass.tracks.texture, sampler = pass.nearest},
  }
}

@(private = "file")
draw_meshes :: proc(
  pass: ^Stage_Pass,
  render: ^sdl.GPURenderPass,
  models: ^Model_Set,
  counts, firsts: ^[MAX_MESHES]u32,
) {
  buffers := [?]sdl.GPUBufferBinding {
    {buffer = models.vertices},
    {buffer = pass.instances.buffer},
    {buffer = models.vertices},
  }
  gpu.BindVertexBuffers(render, 0, raw_data(buffers[:]), len(buffers))
  gpu.BindIndexBuffer(render, {buffer = models.indices}, ._32BIT)
  for index in models.order {
    mesh := models.meshes[index]
    if counts[index] > 0 && mesh.index_count > 0 {
      if pass.tweened[index] {
        next := models.meshes[index + 1].first_vertex - mesh.first_vertex
        buffers[2].offset = u32(next) * size_of(shared.Pack_Vertex)
        gpu.BindVertexBuffers(render, 2, &buffers[2], 1)
      }
      defer if pass.tweened[index] {
        buffers[2].offset = 0
        gpu.BindVertexBuffers(render, 2, &buffers[2], 1)
      }
      gpu.DrawIndexedPrimitives(
        render,
        mesh.index_count,
        counts[index],
        mesh.first_index,
        mesh.first_vertex,
        firsts[index],
      )
    }
  }
}

@(private = "file")
screen_textures :: proc(
  pass: ^Stage_Pass,
  color: ^sdl.GPUTexture,
) -> (
  bindings: [SCREEN_TEXTURES]sdl.GPUTextureSamplerBinding,
) {
  targets := &pass.targets
  layers := &targets.layers[pass.layer]
  textures := [SCREEN_TEXTURES]^sdl.GPUTexture {
    color,
    layers.albedo,
    layers.normal,
    layers.material,
    layers.distance,
    pass.shadow.nearest,
    targets.occlusion,
    pass.mist.texture,
    pass.rain_map.nearest,
    pass.palette_table.texture,
    pass.sweep.swept,
  }
  for texture, index in textures {
    bindings[index] = {
      texture = texture,
      sampler = pass.nearest,
    }
  }
  bindings[MIST_SLOT].sampler = pass.mist.sampler
  bindings[SWEPT_SLOT].sampler = pass.smooth
  return bindings
}

@(private = "file")
light_textures :: proc(
  pass: ^Stage_Pass,
  color, lamps: ^sdl.GPUTexture,
) -> (
  bindings: [LIGHT_TEXTURES]sdl.GPUTextureSamplerBinding,
) {
  screen := screen_textures(pass, color)
  copy(bindings[:], screen[:])
  bindings[SCREEN_TEXTURES] = {
    texture = lamps,
    sampler = pass.nearest,
  }
  return bindings
}

@(private = "file")
draw_screen :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  pipeline: ^sdl.GPUGraphicsPipeline,
  output: ^sdl.GPUTexture,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
  area: Maybe(sdl.Rect) = nil,
) {
  target := sdl.GPUColorTargetInfo {
    texture  = output,
    load_op  = .DONT_CARE,
    store_op = .STORE,
    cycle    = true,
  }
  if frame != nil {
    gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  }
  render := gpu.BeginRenderPass(commands, &target, 1, nil)
  gpu.BindGraphicsPipeline(render, pipeline)
  if area, limited := area.?; limited {
    gpu.SetScissor(render, area)
  }
  gpu.BindFragmentSamplers(render, 0, raw_data(textures), u32(len(textures)))
  gpu.DrawPrimitives(render, 3, 1, 0, 0)
  gpu.EndRenderPass(render)
}

@(private = "file")
draw_edges :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
) {
  target := sdl.GPUColorTargetInfo {
    texture  = pass.targets.layers[pass.layer].lit,
    load_op  = .DONT_CARE,
    store_op = .STORE,
    cycle    = true,
  }
  depth := sdl.GPUDepthStencilTargetInfo {
    texture          = pass.targets.depth,
    clear_depth      = 1,
    load_op          = .CLEAR,
    store_op         = .DONT_CARE,
    stencil_load_op  = .DONT_CARE,
    stencil_store_op = .DONT_CARE,
    cycle            = true,
  }
  whole := screen_textures(pass, pass.targets.whole)
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, &target, 1, &depth)
  gpu.BindGraphicsPipeline(render, pass.light_spread)
  gpu.BindFragmentSamplers(render, 0, raw_data(whole[:]), len(whole))
  gpu.DrawPrimitives(render, 3, 1, 0, 0)
  gpu.BindGraphicsPipeline(render, pass.light_edges)
  gpu.BindFragmentSamplers(render, 0, raw_data(textures), u32(len(textures)))
  gpu.DrawPrimitives(render, 3, 1, 0, 0)
  gpu.EndRenderPass(render)
}

@(private = "file")
draw_opening :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) {
  if frame.cut.w <= 0 {
    return
  }
  area, visible := area_around(frame, stage.cut.at, stage.cut.radius, pass.targets.size)
  if !visible || !find_cuts(pass, stage, frame) {
    return
  }
  screen := screen_textures(pass, pass.empty)
  scene := scene_textures(pass, stage.scene)
  textures: [SCREEN_TEXTURES + SCENE_TEXTURES]sdl.GPUTextureSamplerBinding
  copy(textures[:], screen[:])
  copy(textures[SURFACE_SLOT:], scene[:])
  gpu.TimePass(commands, "Opening")
  pipeline := pass.opening[stage.scene]
  draw_layer(pass, commands, stage, pipeline, textures[:], frame, area, &pass.cuts, &pass.firsts)
  draw_over(pass, commands, pass.cover, frame, area)
}

@(private = "file")
find_cuts :: proc(pass: ^Stage_Pass, stage: ^shared.Stage, frame: ^Frame_Data) -> (found: bool) {
  pass.cuts = {}
  models := &pass.models[stage.scene]
  for &instance in stage.instances {
    if .Cut not_in instance.flags || pass.cuts[instance.mesh] > 0 {
      continue
    }
    mesh := &models.meshes[instance.mesh]
    if box_is_near_cut(frame, &instance.rows, mesh.low, mesh.high) {
      pass.cuts[instance.mesh] = pass.counts[instance.mesh]
      found = true
    }
  }
  return found
}

@(private = "file")
draw_outline :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) {
  if pass.outlined == {} {
    return
  }
  area, visible := area_around(frame, stage.cut.at, OUTLINE_REACH, pass.targets.size)
  if !visible {
    return
  }
  textures := screen_textures(pass, pass.empty)
  gpu.TimePass(commands, "Outline")
  draw_layer(
    pass,
    commands,
    stage,
    pass.hidden[stage.scene],
    textures[:],
    frame,
    area,
    &pass.outlined,
    &pass.outlined_firsts,
  )
  draw_over(pass, commands, pass.outline, frame, area)
}

@(private = "file")
draw_ghost :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) {
  if pass.ghostly == {} {
    return
  }
  box := &stage.ghost
  area, visible := area_of_box(frame, box.low, box.high, pass.targets.size)
  if !visible {
    return
  }
  textures := screen_textures(pass, pass.empty)
  gpu.TimePass(commands, "Ghost")
  draw_layer(
    pass,
    commands,
    stage,
    pass.ghost[stage.scene],
    textures[:],
    frame,
    area,
    &pass.ghostly,
    &pass.ghostly_firsts,
  )
  draw_over(pass, commands, pass.haunt, frame, area, &pass.gas)
}

@(private = "file")
draw_layer :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  pipeline: ^sdl.GPUGraphicsPipeline,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
  area: sdl.Rect,
  counts, firsts: ^[MAX_MESHES]u32,
) {
  target := sdl.GPUColorTargetInfo {
    texture  = pass.targets.mirror,
    load_op  = .CLEAR,
    store_op = .STORE,
    cycle    = true,
  }
  depth := sdl.GPUDepthStencilTargetInfo {
    texture          = pass.targets.depth,
    clear_depth      = 1,
    load_op          = .CLEAR,
    store_op         = .DONT_CARE,
    stencil_load_op  = .DONT_CARE,
    stencil_store_op = .DONT_CARE,
    cycle            = true,
  }
  gpu.PushVertexUniformData(commands, 0, frame, size_of(Frame_Data))
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, &target, 1, &depth)
  gpu.BindGraphicsPipeline(render, pipeline)
  gpu.SetScissor(render, area)
  gpu.BindFragmentSamplers(render, 0, raw_data(textures), u32(len(textures)))
  draw_meshes(pass, render, &pass.models[stage.scene], counts, firsts)
  gpu.EndRenderPass(render)
}

@(private = "file")
draw_over :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  pipeline: ^sdl.GPUGraphicsPipeline,
  frame: ^Frame_Data,
  area: sdl.Rect,
  cells: ^Cell_Map = nil,
) {
  target := sdl.GPUColorTargetInfo {
    texture  = pass.targets.layers[pass.layer].lit,
    load_op  = .LOAD,
    store_op = .STORE,
  }
  textures := screen_textures(pass, pass.targets.mirror)
  if cells != nil {
    textures[MIST_SLOT] = {
      texture = cells.texture,
      sampler = cells.sampler,
    }
  }
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, &target, 1, nil)
  gpu.BindGraphicsPipeline(render, pipeline)
  gpu.SetScissor(render, area)
  gpu.BindFragmentSamplers(render, 0, raw_data(textures[:]), len(textures))
  gpu.DrawPrimitives(render, 3, 1, 0, 0)
  gpu.EndRenderPass(render)
}

@(private = "file")
draw_blended :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  output: ^sdl.GPUTexture,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
  area: Maybe(sdl.Rect) = nil,
) {
  draw_cards(
    pass,
    commands,
    stage,
    output,
    textures,
    frame,
    area,
    "Puffs",
    pass.puffs,
    &pass.blended,
    &pass.blended_firsts,
  )
  draw_cards(
    pass,
    commands,
    stage,
    output,
    textures,
    frame,
    area,
    "Fireflies",
    pass.fireflies,
    &pass.glowing,
    &pass.glowing_firsts,
  )
}

@(private = "file")
draw_blood :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  frame: ^Frame_Data,
) {
  textures := screen_textures(pass, pass.empty)
  draw_cards(
    pass,
    commands,
    stage,
    pass.targets.layers[pass.layer].lit,
    textures[:],
    frame,
    nil,
    "Blood",
    pass.blood,
    &pass.spilled,
    &pass.spilled_firsts,
  )
}

@(private = "file")
draw_cards :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
  output: ^sdl.GPUTexture,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
  area: Maybe(sdl.Rect),
  name: string,
  pipeline: ^sdl.GPUGraphicsPipeline,
  counts, firsts: ^[MAX_MESHES]u32,
) {
  if counts^ == {} {
    return
  }
  gpu.TimePass(commands, name)
  target := sdl.GPUColorTargetInfo {
    texture  = output,
    load_op  = .LOAD,
    store_op = .STORE,
  }
  gpu.PushVertexUniformData(commands, 0, frame, size_of(Frame_Data))
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, &target, 1, nil)
  gpu.BindGraphicsPipeline(render, pipeline)
  if area, limited := area.?; limited {
    gpu.SetScissor(render, area)
  }
  gpu.BindFragmentSamplers(render, 0, raw_data(textures), u32(len(textures)))
  draw_meshes(pass, render, &pass.models[stage.scene], counts, firsts)
  gpu.EndRenderPass(render)
}

@(private = "file")
draw_particles :: proc(
  pass: ^Stage_Pass,
  commands: ^sdl.GPUCommandBuffer,
  pipeline: ^sdl.GPUGraphicsPipeline,
  lit: ^sdl.GPUTexture,
  count: u32,
  textures: []sdl.GPUTextureSamplerBinding,
  frame: ^Frame_Data,
) {
  if count == 0 {
    return
  }
  target := sdl.GPUColorTargetInfo {
    texture  = lit,
    load_op  = .LOAD,
    store_op = .STORE,
  }
  gpu.PushVertexUniformData(commands, 0, frame, size_of(Frame_Data))
  gpu.PushFragmentUniformData(commands, 0, frame, size_of(Frame_Data))
  render := gpu.BeginRenderPass(commands, &target, 1, nil)
  gpu.BindGraphicsPipeline(render, pipeline)
  gpu.BindFragmentSamplers(render, 0, raw_data(textures), u32(len(textures)))
  gpu.DrawPrimitives(render, count * 6, 1, 0, 0)
  gpu.EndRenderPass(render)
}

@(private = "file")
upload_instances :: proc(
  pass: ^Stage_Pass,
  base: ^renderer.Renderer,
  commands: ^sdl.GPUCommandBuffer,
  stage: ^shared.Stage,
) -> bool {
  pass.counts = {}
  pass.tweened = {}
  pass.casters = {}
  pass.shelters = {}
  pass.blended = {}
  pass.glowing = {}
  pass.outlined = {}
  pass.ghostly = {}
  pass.spilled = {}
  if len(stage.instances) == 0 {
    return true
  }
  hidden: [MAX_MESHES]u32
  for instance in stage.instances {
    if instance.tween > 0 {
      pass.tweened[instance.mesh] = true
    }
    if .Only_Rain in instance.flags {
      pass.shelters[instance.mesh] += 1
      continue
    }
    if .Blended in instance.flags {
      pass.blended[instance.mesh] += 1
      continue
    }
    if .Glowing in instance.flags {
      pass.glowing[instance.mesh] += 1
      continue
    }
    if .Outlined in instance.flags {
      pass.outlined[instance.mesh] += 1
      continue
    }
    if .Ghostly in instance.flags {
      pass.ghostly[instance.mesh] += 1
      continue
    }
    if .Spilled in instance.flags {
      pass.spilled[instance.mesh] += 1
      continue
    }
    if .Only_Shadow in instance.flags {
      hidden[instance.mesh] += 1
    } else {
      pass.counts[instance.mesh] += 1
    }
    if .No_Shadow not_in instance.flags {
      pass.casters[instance.mesh] += 1
    }
  }
  places: [Order][MAX_MESHES]u32
  next: u32
  for index in 0 ..< MAX_MESHES {
    total := pass.counts[index] + hidden[index]
    blocked := total - pass.casters[index]
    pass.firsts[index] = next
    pass.caster_firsts[index] = next + blocked
    places[.Blocked][index] = next
    places[.Both][index] = next + blocked
    places[.Hidden][index] = next + pass.counts[index]
    places[.Rain][index] = next + total
    next += total + pass.shelters[index]
    pass.blended_firsts[index] = next
    places[.Blended][index] = next
    next += pass.blended[index]
    pass.glowing_firsts[index] = next
    places[.Glowing][index] = next
    next += pass.glowing[index]
    pass.outlined_firsts[index] = next
    places[.Outlined][index] = next
    next += pass.outlined[index]
    pass.ghostly_firsts[index] = next
    places[.Ghostly][index] = next
    next += pass.ghostly[index]
    pass.spilled_firsts[index] = next
    places[.Spilled][index] = next
    next += pass.spilled[index]
    pass.shelters[index] += pass.casters[index]
  }
  bytes := renderer.stream_map(base, &pass.instances) or_return
  data := slice.reinterpret([]Instance_Data, bytes)
  for instance in stage.instances {
    order := Order.Both
    if .Only_Rain in instance.flags {
      order = .Rain
    } else if .Blended in instance.flags {
      order = .Blended
    } else if .Glowing in instance.flags {
      order = .Glowing
    } else if .Outlined in instance.flags {
      order = .Outlined
    } else if .Ghostly in instance.flags {
      order = .Ghostly
    } else if .Spilled in instance.flags {
      order = .Spilled
    } else if .Only_Shadow in instance.flags {
      order = .Hidden
    } else if .No_Shadow in instance.flags {
      order = .Blocked
    }
    place := &places[order][instance.mesh]
    data[place^] = {
      rows   = instance.rows,
      tint   = instance.tint,
      params = {instance.id, instance.phase, instance.custom, instance.tween},
      flags  = transmute(u32)instance.flags,
    }
    place^ += 1
  }
  renderer.stream_upload(
    base,
    commands,
    &pass.instances,
    len(stage.instances) * size_of(Instance_Data),
  )
  return true
}

@(private = "file")
Order :: enum {
  Blocked,
  Both,
  Hidden,
  Rain,
  Blended,
  Glowing,
  Outlined,
  Ghostly,
  Spilled,
}

@(private = "file")
Blend :: enum {
  None,
  Lit,
  Cover,
  Mark,
  Add,
  Stain,
}

@(private = "file")
targets_resize :: proc(
  targets: ^Targets,
  base: ^renderer.Renderer,
  commands: ^sdl.GPUCommandBuffer,
  native: [2]int,
  samples: int,
  kept, rays: bool,
) -> (
  changed, ok: bool,
) {
  size := native * samples
  if targets.size == size && targets.native == native && targets.kept == kept {
    return false, true
  }
  targets_destroy(targets, base)
  usage := sdl.GPUTextureUsageFlags{.SAMPLER, .COLOR_TARGET}
  for &layers in targets.layers[:2 if kept else 1] {
    layers.albedo = renderer.texture_create(base, size, usage) or_return
    layers.normal = renderer.texture_create(base, size, usage, NORMAL_FORMAT) or_return
    layers.material = renderer.texture_create(base, size, usage) or_return
    layers.distance = renderer.texture_create(base, size, usage, DISTANCE_FORMAT) or_return
    layers.lit = renderer.texture_create(base, size, usage, LIT_FORMAT) or_return
  }
  targets.occlusion = renderer.texture_create(base, native, usage, OCCLUSION_FORMAT) or_return
  if rays {
    written := usage + {.COMPUTE_STORAGE_WRITE}
    targets.lamps = renderer.texture_create(base, native, written) or_return
    target_clear(commands, targets.lamps)
  }
  targets.whole = renderer.texture_create(base, native, usage, LIT_FORMAT) or_return
  if kept {
    targets.lit = renderer.texture_create(base, size, usage, LIT_FORMAT) or_return
  }
  targets.mirror = renderer.texture_create(base, size, usage, LIT_FORMAT) or_return
  targets.depth = renderer.texture_create(
    base,
    size,
    {.DEPTH_STENCIL_TARGET},
    DEPTH_FORMAT,
  ) or_return
  targets.finished = renderer.texture_create(base, native, usage) or_return
  targets.size = size
  targets.native = native
  targets.kept = kept
  return true, true
}

@(private = "file")
targets_destroy :: proc(targets: ^Targets, base: ^renderer.Renderer) {
  textures := [?]^sdl.GPUTexture {
    targets.depth,
    targets.occlusion,
    targets.lamps,
    targets.whole,
    targets.lit,
    targets.mirror,
    targets.finished,
  }
  for texture in textures {
    gpu.ReleaseTexture(base.device, texture)
  }
  for &layers in targets.layers {
    for texture in ([?]^sdl.GPUTexture{layers.albedo, layers.normal, layers.material, layers.distance, layers.lit}) {
      gpu.ReleaseTexture(base.device, texture)
    }
  }
  targets^ = {}
}

@(private)
sampler_create :: proc(
  base: ^renderer.Renderer,
  filter: sdl.GPUFilter,
  address: sdl.GPUSamplerAddressMode,
) -> (
  sampler: ^sdl.GPUSampler,
  ok: bool,
) {
  sampler = gpu.CreateSampler(
    base.device,
    {
      min_filter = filter,
      mag_filter = filter,
      mipmap_mode = .NEAREST,
      address_mode_u = address,
      address_mode_v = address,
      address_mode_w = address,
      max_lod = 16,
    },
  )
  if sampler == nil {
    return nil, renderer.report("Cannot create a sampler")
  }
  return sampler, true
}

@(private = "file")
ROW :: u32(size_of([4]f32))

@(private = "file", rodata)
SURFACE_BUFFERS := [?]sdl.GPUVertexBufferDescription {
  {slot = 0, pitch = size_of(shared.Pack_Vertex), input_rate = .VERTEX},
  {slot = 1, pitch = size_of(Instance_Data), input_rate = .INSTANCE},
  {slot = 2, pitch = size_of(shared.Pack_Vertex), input_rate = .VERTEX},
}

@(private = "file", rodata)
SURFACE_ATTRIBUTES := [?]sdl.GPUVertexAttribute {
  {0, 0, .FLOAT3, u32(offset_of(shared.Pack_Vertex, position))},
  {1, 0, .BYTE4_NORM, u32(offset_of(shared.Pack_Vertex, normal))},
  {2, 0, .FLOAT2, u32(offset_of(shared.Pack_Vertex, uv))},
  {3, 0, .UINT, u32(offset_of(shared.Pack_Vertex, tone))},
  {4, 0, .UBYTE4_NORM, u32(offset_of(shared.Pack_Vertex, material))},
  {5, 1, .FLOAT4, 0},
  {6, 1, .FLOAT4, ROW},
  {7, 1, .FLOAT4, 2 * ROW},
  {8, 1, .FLOAT4, u32(offset_of(Instance_Data, tint))},
  {9, 1, .FLOAT4, u32(offset_of(Instance_Data, params))},
  {10, 1, .UINT, u32(offset_of(Instance_Data, flags))},
  {11, 2, .FLOAT3, u32(offset_of(shared.Pack_Vertex, position))},
  {12, 2, .BYTE4_NORM, u32(offset_of(shared.Pack_Vertex, normal))},
}

@(private = "file")
surface_input :: proc() -> sdl.GPUVertexInputState {
  return {
    vertex_buffer_descriptions = raw_data(SURFACE_BUFFERS[:]),
    num_vertex_buffers = len(SURFACE_BUFFERS),
    vertex_attributes = raw_data(SURFACE_ATTRIBUTES[:]),
    num_vertex_attributes = len(SURFACE_ATTRIBUTES),
  }
}

@(private = "file")
surface_pipeline :: proc(
  base: ^renderer.Renderer,
  vertex, fragment: []u8,
  formats: []sdl.GPUTextureFormat,
) -> (
  pipeline: ^sdl.GPUGraphicsPipeline,
  ok: bool,
) {
  return solid_pipeline(
    base,
    vertex,
    {
      code = fragment,
      samplers = SCENE_TEXTURES,
      uniform_buffers = 1,
      slots = {arrays = {0}, linear = {0, 1}},
    },
    formats,
  )
}

@(private = "file")
solid_pipeline :: proc(
  base: ^renderer.Renderer,
  vertex: []u8,
  fragment: renderer.Shader,
  formats: []sdl.GPUTextureFormat,
) -> (
  pipeline: ^sdl.GPUGraphicsPipeline,
  ok: bool,
) {
  targets: [4]sdl.GPUColorTargetDescription
  for format, index in formats {
    targets[index].format = format
  }
  return renderer.pipeline_create(
    base,
    {code = vertex, uniform_buffers = 1},
    fragment,
    {
      vertex_input_state = surface_input(),
      primitive_type = .TRIANGLELIST,
      rasterizer_state = {cull_mode = .NONE, enable_depth_clip = true},
      depth_stencil_state = {
        compare_op = .LESS,
        enable_depth_test = true,
        enable_depth_write = true,
      },
      target_info = {
        color_target_descriptions = raw_data(targets[:]),
        num_color_targets = u32(len(formats)),
        depth_stencil_format = DEPTH_FORMAT,
        has_depth_stencil_target = true,
      },
    },
  )
}

@(private = "file")
screen_pipeline :: proc(
  base: ^renderer.Renderer,
  fragment: []u8,
  format: sdl.GPUTextureFormat,
  once := false,
  blend := Blend.None,
  textures := SCREEN_TEXTURES,
) -> (
  pipeline: ^sdl.GPUGraphicsPipeline,
  ok: bool,
) {
  target := color_target(format, blend)
  return renderer.pipeline_create(
    base,
    {code = SCREEN_VERTEX},
    {
      code = fragment,
      samplers = u32(textures),
      uniform_buffers = 1,
      slots = {linear = {MIST_SLOT, SWEPT_SLOT}},
    },
    {
      primitive_type = .TRIANGLELIST,
      depth_stencil_state = {
        compare_op = .LESS,
        enable_depth_test = once,
        enable_depth_write = once,
      },
      target_info = {
        color_target_descriptions = &target,
        num_color_targets = 1,
        depth_stencil_format = DEPTH_FORMAT if once else .INVALID,
        has_depth_stencil_target = once,
      },
    },
  )
}

@(private = "file")
color_target :: proc(format: sdl.GPUTextureFormat, blend: Blend) -> sdl.GPUColorTargetDescription {
  if blend == .None {
    return {format = format}
  }
  if blend == .Stain {
    return {
      format = format,
      blend_state = {
        enable_blend = true,
        src_color_blendfactor = .DST_COLOR,
        dst_color_blendfactor = .ZERO,
        color_blend_op = .ADD,
        src_alpha_blendfactor = .ZERO,
        dst_alpha_blendfactor = .ONE,
        alpha_blend_op = .ADD,
      },
    }
  }
  return {
    format = format,
    blend_state = {
      enable_blend = true,
      src_color_blendfactor = .ONE if blend == .Add else .SRC_ALPHA,
      dst_color_blendfactor = .ONE if blend == .Add else .ONE_MINUS_SRC_ALPHA,
      color_blend_op = .ADD,
      src_alpha_blendfactor = .ONE if blend == .Cover || blend == .Mark else .ZERO,
      dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA if blend == .Cover else .ONE,
      alpha_blend_op = .ADD,
    },
  }
}

@(private = "file")
particle_pipeline :: proc(
  base: ^renderer.Renderer,
  vertex, fragment: []u8,
  input := sdl.GPUVertexInputState{},
  blend := Blend.Lit,
) -> (
  pipeline: ^sdl.GPUGraphicsPipeline,
  ok: bool,
) {
  target := color_target(LIT_FORMAT, blend)
  return renderer.pipeline_create(
    base,
    {code = vertex, uniform_buffers = 1},
    {
      code = fragment,
      samplers = SCREEN_TEXTURES,
      uniform_buffers = 1,
      slots = {
        linear = {MIST_SLOT, SWEPT_SLOT},
        vertex = {MATERIAL_SLOT, DISTANCE_SLOT, SHADOW_SLOT, RAIN_SLOT},
      },
    },
    {
      vertex_input_state = input,
      primitive_type = .TRIANGLELIST,
      target_info = {color_target_descriptions = &target, num_color_targets = 1},
    },
  )
}

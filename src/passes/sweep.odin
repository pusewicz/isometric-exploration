package passes

import sdl "vendor:sdl3"

import "engine:gpu"
import "engine:renderer"

@(private)
SWEEP_CELLS :: 256
@(private)
SWEEP_COARSE :: 2
@(private)
SWEEP_SIDES :: 8
@(private)
SWEEP_WAYS :: 6
@(private = "file")
SWEEP_BEAMS :: SWEEP_SIDES * SWEEP_WAYS
@(private = "file")
SWEEP_GROUP :: 8
@(private = "file")
SWEEP_FORMAT :: sdl.GPUTextureFormat.R16G16B16A16_FLOAT

@(private)
Sweep_Pass :: struct {
  start:   ^sdl.GPUComputePipeline,
  coarse:  ^sdl.GPUComputePipeline,
  sweep:   ^sdl.GPUComputePipeline,
  join:    ^sdl.GPUComputePipeline,
  bounce:  ^sdl.GPUComputePipeline,
  matter:  ^sdl.GPUTexture,
  bounced: ^sdl.GPUTexture,
  broad:   ^sdl.GPUTexture,
  beams:   ^sdl.GPUTexture,
  first:   ^sdl.GPUTexture,
  swept:   ^sdl.GPUTexture,
}

@(private)
sweep_pass_init :: proc(pass: ^Sweep_Pass, base: ^renderer.Renderer) -> bool {
  pass.start = pipeline(base, SWEEP_START_COMPUTE, 2) or_return
  pass.coarse = pipeline(base, SWEEP_COARSE_COMPUTE, 1, {arrays = {1}}) or_return
  pass.sweep = pipeline(base, SWEEP_COMPUTE, 1, {arrays = {1}}) or_return
  pass.join = pipeline(base, SWEEP_JOIN_COMPUTE, 1, {arrays = {0}}) or_return
  pass.bounce = pipeline(base, SWEEP_BOUNCE_COMPUTE, 3) or_return
  cells := [2]int{SWEEP_CELLS, SWEEP_CELLS}
  pass.matter = target(base, cells) or_return
  pass.bounced = target(base, cells) or_return
  pass.broad = target(base, cells / SWEEP_COARSE, SWEEP_BEAMS) or_return
  pass.beams = target(base, cells, SWEEP_BEAMS) or_return
  pass.first = target(base, cells / SWEEP_COARSE * {2, 1}) or_return
  pass.swept = target(base, cells * {2, 1}) or_return
  return true
}

@(private)
sweep_pass_ready :: proc(pass: ^Sweep_Pass) -> bool {
  ready := true
  for pipeline in ([?]^sdl.GPUComputePipeline{pass.start, pass.coarse, pass.sweep, pass.join, pass.bounce}) {
    ready &= gpu.ComputePipelineReady(pipeline)
  }
  return ready
}

@(private)
sweep_pass_destroy :: proc(pass: ^Sweep_Pass, base: ^renderer.Renderer) {
  for pipeline in ([?]^sdl.GPUComputePipeline{pass.start, pass.coarse, pass.sweep, pass.join, pass.bounce}) {
    gpu.ReleaseComputePipeline(base.device, pipeline)
  }
  for texture in ([?]^sdl.GPUTexture{pass.matter, pass.bounced, pass.broad, pass.beams, pass.first, pass.swept}) {
    gpu.ReleaseTexture(base.device, texture)
  }
}

@(private)
sweep_pass_draw :: proc(
  pass: ^Sweep_Pass,
  commands: ^sdl.GPUCommandBuffer,
  plan, shadow: ^sdl.GPUTexture,
  frame: ^Frame_Data,
) {
  tiles := [3]u32{SWEEP_CELLS / SWEEP_GROUP, SWEEP_CELLS / SWEEP_GROUP, 1}
  coarse := tiles / {SWEEP_COARSE, SWEEP_COARSE, 1}
  beams := [3]u32{1, 1, SWEEP_BEAMS}
  gpu.PushComputeUniformData(commands, 0, frame, size_of(Frame_Data))
  gpu.TimePass(commands, "Sweep")
  work := gpu.BeginComputePass(commands)
  gpu.DispatchCompute(work, pass.start, {plan, shadow}, pass.matter, tiles)
  gpu.DispatchCompute(work, pass.coarse, {pass.matter}, pass.broad, beams)
  gpu.DispatchCompute(work, pass.join, {pass.broad}, pass.first, coarse)
  gpu.DispatchCompute(work, pass.bounce, {plan, pass.matter, pass.first}, pass.bounced, tiles)
  gpu.DispatchCompute(work, pass.sweep, {pass.bounced}, pass.beams, beams)
  gpu.DispatchCompute(work, pass.join, {pass.beams}, pass.swept, tiles)
  gpu.EndComputePass(work)
}

@(private = "file")
pipeline :: proc(
  base: ^renderer.Renderer,
  code: []u8,
  reads: u32,
  arrays := gpu.Slots{},
) -> (
  result: ^sdl.GPUComputePipeline,
  ok: bool,
) {
  return renderer.compute_pipeline_create(base, code, reads, SWEEP_FORMAT, arrays)
}

@(private = "file")
target :: proc(
  base: ^renderer.Renderer,
  size: [2]int,
  layers := 1,
) -> (
  texture: ^sdl.GPUTexture,
  ok: bool,
) {
  texture = gpu.CreateTexture(
    base.device,
    {
      type = .D2_ARRAY if layers > 1 else .D2,
      format = SWEEP_FORMAT,
      usage = {.SAMPLER, .COMPUTE_STORAGE_WRITE},
      width = u32(size.x),
      height = u32(size.y),
      layer_count_or_depth = u32(layers),
      num_levels = 1,
    },
  )
  if texture == nil {
    return nil, renderer.report("Cannot create a texture for the light")
  }
  return texture, true
}

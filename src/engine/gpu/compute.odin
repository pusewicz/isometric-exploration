package gpu

import "core:log"
import "core:slice"
import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private)
Compute_Pipeline :: struct {
  state:    Pipeline_State,
  released: bool,
  handle:   wgpu.ComputePipeline,
  layout:   wgpu.PipelineLayout,
  textures: wgpu.BindGroupLayout,
  code:     string,
  entry:    string,
  reads:    int,
}

CreateComputePipeline :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUComputePipelineCreateInfo,
  output: sdl.GPUTextureFormat,
  arrays: Slots,
) -> ^sdl.GPUComputePipeline {
  pipeline := new(Compute_Pipeline)
  pipeline.code = string(info.code[:info.code_size])
  pipeline.entry = string(info.entrypoint)
  pipeline.reads = int(info.num_readonly_storage_textures)
  entries: [MAX_SLOTS]wgpu.BindGroupLayoutEntry
  for slot in 0 ..< pipeline.reads {
    entries[slot] = {
      binding = u32(slot),
      visibility = {.Compute},
      texture = {
        sampleType = .UnfilterableFloat,
        viewDimension = ._2DArray if slot in arrays.arrays else ._2D,
      },
    }
  }
  entries[pipeline.reads] = {
    binding = u32(pipeline.reads),
    visibility = {.Compute},
    storageTexture = {
      access = .WriteOnly,
      format = texture_format(output),
      viewDimension = ._2DArray if pipeline.reads in arrays.arrays else ._2D,
    },
  }
  pipeline.textures = wgpu.DeviceCreateBindGroupLayout(
    graphics.device,
    &{entryCount = uint(pipeline.reads + 1), entries = raw_data(entries[:])},
  )
  layouts := [GROUP_COUNT]wgpu.BindGroupLayout {
    graphics.empty_layout,
    graphics.empty_layout,
    pipeline.textures,
    graphics.uniform_layout,
  }
  pipeline.layout = wgpu.DeviceCreatePipelineLayout(
    graphics.device,
    &{bindGroupLayoutCount = GROUP_COUNT, bindGroupLayouts = raw_data(layouts[:])},
  )
  when ODIN_OS != .JS {
    if !ComputePipelineReady((^sdl.GPUComputePipeline)(pipeline)) {
      ReleaseComputePipeline(device, (^sdl.GPUComputePipeline)(pipeline))
      return nil
    }
  }
  return (^sdl.GPUComputePipeline)(pipeline)
}

ComputePipelineReady :: proc(handle: ^sdl.GPUComputePipeline) -> bool {
  pipeline := (^Compute_Pipeline)(handle)
  if pipeline.state == .New {
    pipeline.state = .Compiling
    module := module_create(pipeline.code)
    defer wgpu.ShaderModuleRelease(module)
    compute_pipeline_build(
      pipeline,
      &{layout = pipeline.layout, compute = {module = module, entryPoint = pipeline.entry}},
    )
  }
  return pipeline.state == .Ready
}

@(private)
compute_pipeline_finish :: proc(
  pipeline: ^Compute_Pipeline,
  handle: wgpu.ComputePipeline,
  ok: bool,
  message: string,
) {
  if pipeline.released {
    if handle != nil {
      wgpu.ComputePipelineRelease(handle)
    }
    free(pipeline)
    return
  }
  if !ok {
    pipeline.state = .Failed
    graphics.errors += 1
    log.errorf("WebGPU cannot compile a compute shader: %s", message)
    device_fail("The graphics card cannot run a shader of the game")
    return
  }
  pipeline.handle = handle
  pipeline.state = .Ready
}

ReleaseComputePipeline :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUComputePipeline) {
  pipeline := (^Compute_Pipeline)(handle)
  if pipeline == nil {
    return
  }
  wgpu.PipelineLayoutRelease(pipeline.layout)
  wgpu.BindGroupLayoutRelease(pipeline.textures)
  if pipeline.state == .Compiling {
    pipeline.released = true
    return
  }
  if pipeline.handle != nil {
    wgpu.ComputePipelineRelease(pipeline.handle)
  }
  free(pipeline)
}

PushComputeUniformData :: proc(
  handle: ^sdl.GPUCommandBuffer,
  slot: u32,
  data: rawptr,
  length: u32,
) {
  commands := (^Commands)(handle)
  commands.threads = uniform_push(commands, slice.bytes_from_ptr(data, int(length)))
}

BeginComputePass :: proc(handle: ^sdl.GPUCommandBuffer) -> ^sdl.GPUComputePass {
  commands := (^Commands)(handle)
  writes: wgpu.PassTimestampWrites
  commands.compute = wgpu.CommandEncoderBeginComputePass(
    commands.encoder,
    &{timestampWrites = timing_begin(commands, &writes)},
  )
  return (^sdl.GPUComputePass)(commands)
}

EndComputePass :: proc(handle: ^sdl.GPUComputePass) {
  commands := (^Commands)(handle)
  wgpu.ComputePassEncoderEnd(commands.compute)
  wgpu.ComputePassEncoderRelease(commands.compute)
  commands.compute = nil
}

DispatchCompute :: proc(
  handle: ^sdl.GPUComputePass,
  pipeline: ^sdl.GPUComputePipeline,
  reads: []^sdl.GPUTexture,
  output: ^sdl.GPUTexture,
  groups: [3]u32,
) {
  commands := (^Commands)(handle)
  pipeline := (^Compute_Pipeline)(pipeline)
  assert(len(reads) == pipeline.reads, "The shader reads another number of textures")
  entries: [MAX_SLOTS]wgpu.BindGroupEntry
  for texture, slot in reads {
    entries[slot] = {
      binding     = u32(slot),
      textureView = (^Texture)(texture).view,
    }
  }
  entries[len(reads)] = {
    binding     = u32(len(reads)),
    textureView = (^Texture)(output).view,
  }
  group := wgpu.DeviceCreateBindGroup(
    graphics.device,
    &{
      layout = pipeline.textures,
      entryCount = uint(len(reads) + 1),
      entries = raw_data(entries[:]),
    },
  )
  wgpu.ComputePassEncoderSetPipeline(commands.compute, pipeline.handle)
  wgpu.ComputePassEncoderSetBindGroup(commands.compute, 0, graphics.empty_group)
  wgpu.ComputePassEncoderSetBindGroup(commands.compute, 1, graphics.empty_group)
  wgpu.ComputePassEncoderSetBindGroup(commands.compute, 2, group)
  wgpu.ComputePassEncoderSetBindGroup(
    commands.compute,
    3,
    graphics.uniform_group,
    {commands.threads},
  )
  wgpu.ComputePassEncoderDispatchWorkgroups(commands.compute, groups.x, groups.y, groups.z)
  wgpu.BindGroupRelease(group)
}

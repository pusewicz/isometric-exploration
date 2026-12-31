package renderer

import "core:slice"
import sdl "vendor:sdl3"

import "engine:gpu"

PICTURE_FORMAT :: sdl.GPUTextureFormat.R8G8B8A8_UNORM

Shader :: struct {
  code:            []u8,
  samplers:        u32,
  storage_buffers: u32,
  uniform_buffers: u32,
  slots:           gpu.Slots,
}

Stream :: struct {
  buffer:   ^sdl.GPUBuffer,
  transfer: ^sdl.GPUTransferBuffer,
  size:     int,
}

texture_create :: proc(
  renderer: ^Renderer,
  size: [2]int,
  usage: sdl.GPUTextureUsageFlags,
  format := PICTURE_FORMAT,
) -> (
  texture: ^sdl.GPUTexture,
  ok: bool,
) {
  texture = gpu.CreateTexture(
    renderer.device,
    {
      type = .D2,
      format = format,
      usage = usage,
      width = u32(size.x),
      height = u32(size.y),
      layer_count_or_depth = 1,
      num_levels = 1,
    },
  )
  if texture == nil {
    return nil, report("Cannot create a texture")
  }
  return texture, true
}

texture_load :: proc(renderer: ^Renderer, png: []u8) -> (texture: ^sdl.GPUTexture, ok: bool) {
  image := image_decode(png, context.temp_allocator) or_return
  texture = texture_create(renderer, image.size, {.SAMPLER}) or_return
  if !texture_fill(renderer, texture, image.size, slice.to_bytes(image.pixels)) {
    gpu.ReleaseTexture(renderer.device, texture)
    return nil, false
  }
  return texture, true
}

stream_create :: proc(
  renderer: ^Renderer,
  usage: sdl.GPUBufferUsageFlags,
  size: int,
) -> (
  stream: Stream,
  ok: bool,
) {
  stream.size = size
  stream.transfer = transfer_create(renderer, .UPLOAD, size) or_return
  stream.buffer = gpu.CreateBuffer(renderer.device, {usage = usage, size = u32(size)})
  if stream.buffer == nil {
    stream_destroy(renderer, &stream)
    return {}, report("Cannot create a buffer")
  }
  return stream, true
}

stream_destroy :: proc(renderer: ^Renderer, stream: ^Stream) {
  gpu.ReleaseBuffer(renderer.device, stream.buffer)
  gpu.ReleaseTransferBuffer(renderer.device, stream.transfer)
  stream^ = {}
}

stream_map :: proc(renderer: ^Renderer, stream: ^Stream) -> (bytes: []u8, ok: bool) {
  mapped := ([^]u8)(gpu.MapTransferBuffer(renderer.device, stream.transfer, true))
  if mapped == nil {
    return nil, report("Cannot map a buffer")
  }
  return mapped[:stream.size], true
}

stream_upload :: proc(
  renderer: ^Renderer,
  commands: ^sdl.GPUCommandBuffer,
  stream: ^Stream,
  size: int,
) {
  gpu.UnmapTransferBuffer(renderer.device, stream.transfer)
  pass := gpu.BeginCopyPass(commands)
  gpu.UploadToBuffer(
    pass,
    {transfer_buffer = stream.transfer},
    {buffer = stream.buffer, size = u32(size)},
    true,
  )
  gpu.EndCopyPass(pass)
}

pipeline_create :: proc(
  renderer: ^Renderer,
  vertex, fragment: Shader,
  info: sdl.GPUGraphicsPipelineCreateInfo,
) -> (
  pipeline: ^sdl.GPUGraphicsPipeline,
  ok: bool,
) {
  info := info
  info.vertex_shader = create_shader(renderer, vertex, "vertex_main", .VERTEX) or_return
  defer gpu.ReleaseShader(renderer.device, info.vertex_shader)
  info.fragment_shader = create_shader(renderer, fragment, "fragment_main", .FRAGMENT) or_return
  defer gpu.ReleaseShader(renderer.device, info.fragment_shader)
  pipeline = gpu.CreateGraphicsPipeline(renderer.device, info)
  if pipeline == nil {
    return nil, report("Cannot create a pipeline")
  }
  return pipeline, true
}

compute_pipeline_create :: proc(
  renderer: ^Renderer,
  code: []u8,
  reads: u32,
  output: sdl.GPUTextureFormat,
  arrays: gpu.Slots,
) -> (
  pipeline: ^sdl.GPUComputePipeline,
  ok: bool,
) {
  info := sdl.GPUComputePipelineCreateInfo {
    code                          = raw_data(code),
    code_size                     = len(code),
    entrypoint                    = "compute_main",
    num_readonly_storage_textures = reads,
    num_uniform_buffers           = 1,
  }
  pipeline = gpu.CreateComputePipeline(renderer.device, info, output, arrays)
  if pipeline == nil {
    return nil, report("Cannot create a compute pipeline")
  }
  return pipeline, true
}

@(private)
transfer_create :: proc(
  renderer: ^Renderer,
  usage: sdl.GPUTransferBufferUsage,
  size: int,
) -> (
  buffer: ^sdl.GPUTransferBuffer,
  ok: bool,
) {
  buffer = gpu.CreateTransferBuffer(renderer.device, {usage = usage, size = u32(size)})
  if buffer == nil {
    return nil, report("Cannot create a transfer buffer")
  }
  return buffer, true
}

texture_fill :: proc(
  renderer: ^Renderer,
  texture: ^sdl.GPUTexture,
  size: [2]int,
  bytes: []u8,
) -> bool {
  buffer := transfer_create(renderer, .UPLOAD, len(bytes)) or_return
  defer gpu.ReleaseTransferBuffer(renderer.device, buffer)
  mapped := ([^]u8)(gpu.MapTransferBuffer(renderer.device, buffer, false))
  if mapped == nil {
    return report("Cannot map the texture")
  }
  copy(mapped[:len(bytes)], bytes)
  gpu.UnmapTransferBuffer(renderer.device, buffer)
  commands := gpu.AcquireCommandBuffer(renderer.device)
  if commands == nil {
    return report("Cannot create a command buffer")
  }
  pass := gpu.BeginCopyPass(commands)
  gpu.UploadToTexture(
    pass,
    {transfer_buffer = buffer},
    {texture = texture, w = u32(size.x), h = u32(size.y), d = 1},
    false,
  )
  gpu.EndCopyPass(pass)
  return submit(commands)
}

@(private = "file")
create_shader :: proc(
  renderer: ^Renderer,
  desc: Shader,
  entry: cstring,
  stage: sdl.GPUShaderStage,
) -> (
  shader: ^sdl.GPUShader,
  ok: bool,
) {
  shader = gpu.CreateShader(
    renderer.device,
    {
      code = raw_data(desc.code),
      code_size = len(desc.code),
      entrypoint = entry,
      stage = stage,
      num_samplers = desc.samplers,
      num_storage_buffers = desc.storage_buffers,
      num_uniform_buffers = desc.uniform_buffers,
    },
    desc.slots,
  )
  if shader == nil {
    return nil, report("Cannot create a shader")
  }
  return shader, true
}

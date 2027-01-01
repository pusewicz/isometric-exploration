package gpu

import "base:runtime"
import "core:log"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"
import "webgpu:wgpu"

UNIFORM_WINDOW :: 8192
UNIFORM_STEP :: 256
UNIFORM_CAPACITY :: 512 * 1024
GROUP_COUNT :: 4
MAX_ATTRIBUTES :: 16
MAX_BUFFERS :: 4
MAX_COLORS :: 8

Device_State :: enum {
  Waiting,
  Ready,
  Failed,
}

@(private)
Graphics :: struct {
  state:          Device_State,
  failure:        [dynamic; 256]u8,
  ctx:            runtime.Context,
  instance:       wgpu.Instance,
  surface:        wgpu.Surface,
  adapter:        wgpu.Adapter,
  device:         wgpu.Device,
  queue:          wgpu.Queue,
  surface_format: wgpu.TextureFormat,
  surface_size:   [2]int,
  window_texture: wgpu.Texture,
  window_view:    wgpu.TextureView,
  uniforms:       wgpu.Buffer,
  uniform_data:   []u8,
  empty_layout:   wgpu.BindGroupLayout,
  uniform_layout: wgpu.BindGroupLayout,
  empty_group:    wgpu.BindGroup,
  uniform_group:  wgpu.BindGroup,
  blit:           Blit,
  timer:          Timer,
  errors:         int,
  closing:        bool,
}

@(private)
graphics: Graphics

@(private)
Texture :: struct {
  handle: wgpu.Texture,
  view:   wgpu.TextureView,
  format: wgpu.TextureFormat,
  size:   [2]int,
  layers: int,
  levels: int,
}

@(private)
Buffer :: struct {
  handle: wgpu.Buffer,
  metal:  rawptr,
  size:   int,
}

@(private = "file")
Transfer :: struct {
  bytes: []u8,
}

@(private = "file")
Sampler :: struct {
  handle: wgpu.Sampler,
}

@(private)
Shader :: struct {
  code:     string,
  entry:    string,
  samplers: int,
  slots:    Slots,
}

@(private)
Pipeline_State :: enum {
  New,
  Compiling,
  Ready,
  Failed,
}

@(private)
Input_Buffer :: struct {
  attributes: [dynamic; MAX_ATTRIBUTES]wgpu.VertexAttribute,
  pitch:      u64,
  step:       wgpu.VertexStepMode,
}

@(private)
Color :: struct {
  format: wgpu.TextureFormat,
  blends: bool,
  blend:  wgpu.BlendState,
}

@(private)
Pipeline :: struct {
  state:    Pipeline_State,
  released: bool,
  handle:   wgpu.RenderPipeline,
  layout:   wgpu.PipelineLayout,
  inputs:   wgpu.BindGroupLayout,
  textures: wgpu.BindGroupLayout,
  vertex:   Shader,
  fragment: Shader,
  buffers:  [dynamic; MAX_BUFFERS]Input_Buffer,
  colors:   [dynamic; MAX_COLORS]Color,
  depth:    bool,
}

@(private)
Commands :: struct {
  encoder:        wgpu.CommandEncoder,
  pass:           wgpu.RenderPassEncoder,
  compute:        wgpu.ComputePassEncoder,
  pipeline:       ^Pipeline,
  uniform_used:   int,
  vertex:         u32,
  fragment:       u32,
  threads:        u32,
  timing:         ^Timing_Set,
  timing_name:    string,
  timing_skipped: bool,
}

device_state :: proc() -> Device_State {
  return graphics.state
}

device_failure :: proc() -> string {
  return string(graphics.failure[:])
}

device_errors :: proc() -> int {
  return graphics.errors
}

device_name :: proc() -> string {
  info, status := wgpu.AdapterGetInfo(graphics.adapter)
  if status != .Success {
    return "unknown"
  }
  defer wgpu.AdapterInfoFreeMembers(info)
  return strings.concatenate({info.vendor, " ", info.architecture}, context.temp_allocator)
}

device_handle :: proc() -> ^sdl.GPUDevice {
  return (^sdl.GPUDevice)(&graphics)
}

@(private)
device_fail :: proc(message: string) {
  clear(&graphics.failure)
  append(&graphics.failure, message[:min(len(message), cap(graphics.failure))])
  graphics.state = .Failed
}

@(private)
device_start :: proc(device: wgpu.Device) {
  graphics.device = device
  graphics.queue = wgpu.DeviceGetQueue(device)
  graphics.surface_format = surface_format_choose()
  shared_objects_create()
  blit_create(&graphics.blit)
  graphics.state = .Ready
}

@(private = "file")
surface_format_choose :: proc() -> wgpu.TextureFormat {
  if graphics.surface == nil {
    return .RGBA8Unorm
  }
  capabilities, _ := wgpu.SurfaceGetCapabilities(graphics.surface, graphics.adapter)
  defer wgpu.SurfaceCapabilitiesFreeMembers(capabilities)
  for format in capabilities.formats[:capabilities.formatCount] {
    if format == .BGRA8Unorm || format == .RGBA8Unorm {
      return format
    }
  }
  return .BGRA8Unorm
}

@(private)
on_error :: proc "c" (device: ^wgpu.Device, type: wgpu.ErrorType, message: string, _, _: rawptr) {
  context = graphics.ctx
  graphics.errors += 1
  log.errorf("WebGPU: %v: %s", type, message)
}

@(private = "file")
shared_objects_create :: proc() {
  graphics.uniform_data = make([]u8, UNIFORM_CAPACITY)
  graphics.uniforms = wgpu.DeviceCreateBuffer(
    graphics.device,
    &{usage = {.Uniform, .CopyDst}, size = UNIFORM_CAPACITY},
  )
  graphics.empty_layout = wgpu.DeviceCreateBindGroupLayout(graphics.device, &{})
  graphics.empty_group = wgpu.DeviceCreateBindGroup(
    graphics.device,
    &{layout = graphics.empty_layout},
  )
  entry := wgpu.BindGroupLayoutEntry {
    binding = 0,
    visibility = {.Vertex, .Fragment, .Compute},
    buffer = {type = .Uniform, hasDynamicOffset = true},
  }
  graphics.uniform_layout = wgpu.DeviceCreateBindGroupLayout(
    graphics.device,
    &{entryCount = 1, entries = &entry},
  )
  binding := wgpu.BindGroupEntry {
    binding = 0,
    buffer  = graphics.uniforms,
    size    = UNIFORM_WINDOW,
  }
  graphics.uniform_group = wgpu.DeviceCreateBindGroup(
    graphics.device,
    &{layout = graphics.uniform_layout, entryCount = 1, entries = &binding},
  )
}

CreateTexture :: proc(device: ^sdl.GPUDevice, info: sdl.GPUTextureCreateInfo) -> ^sdl.GPUTexture {
  usage := wgpu.TextureUsageFlags{.CopyDst}
  if info.usage == {.COLOR_TARGET} {
    usage += {.CopySrc}
  }
  if .SAMPLER in info.usage {
    usage += {.TextureBinding}
  }
  if .COMPUTE_STORAGE_WRITE in info.usage {
    usage += {.StorageBinding}
  }
  if .COLOR_TARGET in info.usage || .DEPTH_STENCIL_TARGET in info.usage {
    usage += {.RenderAttachment}
  }
  texture := new(Texture)
  texture.format = texture_format(info.format)
  texture.size = {int(info.width), int(info.height)}
  texture.layers = int(info.layer_count_or_depth)
  texture.levels = int(info.num_levels)
  texture.handle = wgpu.DeviceCreateTexture(
    graphics.device,
    &{
      usage = usage,
      dimension = ._2D,
      size = {info.width, info.height, info.layer_count_or_depth},
      format = texture.format,
      mipLevelCount = info.num_levels,
      sampleCount = 1,
    },
  )
  texture.view = wgpu.TextureCreateView(
    texture.handle,
    &{
      format = texture.format,
      dimension = ._2DArray if info.type == .D2_ARRAY else ._2D,
      mipLevelCount = info.num_levels,
      arrayLayerCount = info.layer_count_or_depth,
    },
  )
  return (^sdl.GPUTexture)(texture)
}

ReleaseTexture :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUTexture) {
  texture := (^Texture)(handle)
  if texture == nil {
    return
  }
  wgpu.TextureViewRelease(texture.view)
  wgpu.TextureDestroy(texture.handle)
  wgpu.TextureRelease(texture.handle)
  free(texture)
}

CreateBuffer :: proc(device: ^sdl.GPUDevice, info: sdl.GPUBufferCreateInfo) -> ^sdl.GPUBuffer {
  usage := wgpu.BufferUsageFlags{.CopyDst}
  if .VERTEX in info.usage {
    usage += {.Vertex}
  }
  if .INDEX in info.usage {
    usage += {.Index}
  }
  buffer := new(Buffer)
  buffer.size = runtime.align_forward_int(int(info.size), 4)
  buffer.handle = wgpu.DeviceCreateBuffer(
    graphics.device,
    &{usage = usage, size = u64(buffer.size)},
  )
  return (^sdl.GPUBuffer)(buffer)
}

ReleaseBuffer :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUBuffer) {
  buffer := (^Buffer)(handle)
  if buffer == nil {
    return
  }
  wgpu.BufferDestroy(buffer.handle)
  wgpu.BufferRelease(buffer.handle)
  free(buffer)
}

CreateTransferBuffer :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUTransferBufferCreateInfo,
) -> ^sdl.GPUTransferBuffer {
  bytes, error := make([]u8, runtime.align_forward_int(int(info.size), 4))
  if error != nil {
    return nil
  }
  transfer := new(Transfer)
  transfer.bytes = bytes
  return (^sdl.GPUTransferBuffer)(transfer)
}

ReleaseTransferBuffer :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUTransferBuffer) {
  transfer := (^Transfer)(handle)
  if transfer == nil {
    return
  }
  delete(transfer.bytes)
  free(transfer)
}

MapTransferBuffer :: proc(
  device: ^sdl.GPUDevice,
  handle: ^sdl.GPUTransferBuffer,
  cycle: bool,
) -> rawptr {
  return raw_data((^Transfer)(handle).bytes)
}

UnmapTransferBuffer :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUTransferBuffer) {
}

CreateSampler :: proc(device: ^sdl.GPUDevice, info: sdl.GPUSamplerCreateInfo) -> ^sdl.GPUSampler {
  sampler := new(Sampler)
  sampler.handle = wgpu.DeviceCreateSampler(
    graphics.device,
    &{
      addressModeU = address_mode(info.address_mode_u),
      addressModeV = address_mode(info.address_mode_v),
      addressModeW = address_mode(info.address_mode_w),
      magFilter = .Linear if info.mag_filter == .LINEAR else .Nearest,
      minFilter = .Linear if info.min_filter == .LINEAR else .Nearest,
      mipmapFilter = .Linear if info.mipmap_mode == .LINEAR else .Nearest,
      lodMinClamp = info.min_lod,
      lodMaxClamp = info.max_lod,
      maxAnisotropy = 1,
    },
  )
  return (^sdl.GPUSampler)(sampler)
}

ReleaseSampler :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUSampler) {
  sampler := (^Sampler)(handle)
  if sampler == nil {
    return
  }
  wgpu.SamplerRelease(sampler.handle)
  free(sampler)
}

CreateShader :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUShaderCreateInfo,
  slots: Slots,
) -> ^sdl.GPUShader {
  shader := new(Shader)
  shader.code = string(info.code[:info.code_size])
  shader.entry = string(info.entrypoint)
  shader.samplers = int(info.num_samplers)
  shader.slots = slots
  return (^sdl.GPUShader)(shader)
}

ReleaseShader :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUShader) {
  free((^Shader)(handle))
}

@(private)
module_create :: proc(code: string) -> wgpu.ShaderModule {
  source := wgpu.ShaderSourceWGSL {
    sType = .ShaderSourceWGSL,
    code  = code,
  }
  return wgpu.DeviceCreateShaderModule(graphics.device, &{nextInChain = &source})
}

CreateGraphicsPipeline :: proc(
  device: ^sdl.GPUDevice,
  info: sdl.GPUGraphicsPipelineCreateInfo,
) -> ^sdl.GPUGraphicsPipeline {
  pipeline := new(Pipeline)
  pipeline.vertex = (^Shader)(info.vertex_shader)^
  pipeline.fragment = (^Shader)(info.fragment_shader)^
  pipeline.depth = info.target_info.has_depth_stencil_target
  input := info.vertex_input_state
  for description in input.vertex_buffer_descriptions[:input.num_vertex_buffers] {
    buffer := Input_Buffer {
      pitch = u64(description.pitch),
      step  = .Instance if description.input_rate == .INSTANCE else .Vertex,
    }
    for attribute in input.vertex_attributes[:input.num_vertex_attributes] {
      if attribute.buffer_slot == description.slot {
        added := append(
          &buffer.attributes,
          wgpu.VertexAttribute {
            format = vertex_format(attribute.format),
            offset = u64(attribute.offset),
            shaderLocation = attribute.location,
          },
        )
        assert(added == 1, "MAX_ATTRIBUTES is too small")
      }
    }
    assert(append(&pipeline.buffers, buffer) == 1, "MAX_BUFFERS is too small")
  }
  for description in info.target_info.color_target_descriptions[:info.target_info.num_color_targets] {
    color := Color {
      format = texture_format(description.format),
      blends = description.blend_state.enable_blend,
    }
    if color.blends {
      color.blend = blend_state(description.blend_state)
    }
    assert(append(&pipeline.colors, color) == 1, "MAX_COLORS is too small")
  }
  if pipeline.vertex.samplers > 0 {
    pipeline.inputs = texture_layout_create(&pipeline.vertex, {.Vertex})
  }
  pipeline.textures = texture_layout_create(&pipeline.fragment, {.Fragment})
  layouts := [GROUP_COUNT]wgpu.BindGroupLayout {
    pipeline.inputs if pipeline.inputs != nil else graphics.empty_layout,
    graphics.uniform_layout,
    pipeline.textures,
    graphics.uniform_layout,
  }
  pipeline.layout = wgpu.DeviceCreatePipelineLayout(
    graphics.device,
    &{bindGroupLayoutCount = GROUP_COUNT, bindGroupLayouts = raw_data(layouts[:])},
  )
  when ODIN_OS != .JS {
    if !PipelineReady((^sdl.GPUGraphicsPipeline)(pipeline)) {
      ReleaseGraphicsPipeline(device, (^sdl.GPUGraphicsPipeline)(pipeline))
      return nil
    }
  }
  return (^sdl.GPUGraphicsPipeline)(pipeline)
}

PipelineReady :: proc(handle: ^sdl.GPUGraphicsPipeline) -> bool {
  pipeline := (^Pipeline)(handle)
  if pipeline.state == .New {
    pipeline.state = .Compiling
    pipeline_compile(pipeline)
  }
  return pipeline.state == .Ready
}

@(private = "file")
pipeline_compile :: proc(pipeline: ^Pipeline) {
  buffers: [MAX_BUFFERS]wgpu.VertexBufferLayout
  for &buffer, index in pipeline.buffers {
    buffers[index] = {
      stepMode       = buffer.step,
      arrayStride    = buffer.pitch,
      attributeCount = len(buffer.attributes),
      attributes     = raw_data(buffer.attributes[:]),
    }
  }
  targets: [MAX_COLORS]wgpu.ColorTargetState
  for &color, index in pipeline.colors {
    targets[index] = {
      format    = color.format,
      blend     = &color.blend if color.blends else nil,
      writeMask = wgpu.ColorWriteMaskFlags_All,
    }
  }
  face := wgpu.StencilFaceState {
    compare     = .Always,
    failOp      = .Keep,
    depthFailOp = .Keep,
    passOp      = .Keep,
  }
  depth := wgpu.DepthStencilState {
    format            = .Depth32Float,
    depthWriteEnabled = .True,
    depthCompare      = .Less,
    stencilFront      = face,
    stencilBack       = face,
  }
  vertex := module_create(pipeline.vertex.code)
  fragment := module_create(pipeline.fragment.code)
  defer wgpu.ShaderModuleRelease(vertex)
  defer wgpu.ShaderModuleRelease(fragment)
  pipeline_build(
    pipeline,
    &{
      layout = pipeline.layout,
      vertex = {
        module = vertex,
        entryPoint = pipeline.vertex.entry,
        bufferCount = len(pipeline.buffers),
        buffers = raw_data(buffers[:]),
      },
      primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
      depthStencil = &depth if pipeline.depth else nil,
      multisample = {count = 1, mask = max(u32)},
      fragment = &{
        module = fragment,
        entryPoint = pipeline.fragment.entry,
        targetCount = len(pipeline.colors),
        targets = raw_data(targets[:]),
      },
    },
  )
}

@(private)
pipeline_finish :: proc(
  pipeline: ^Pipeline,
  handle: wgpu.RenderPipeline,
  ok: bool,
  message: string,
) {
  if pipeline.released {
    if handle != nil {
      wgpu.RenderPipelineRelease(handle)
    }
    free(pipeline)
    return
  }
  if !ok {
    pipeline.state = .Failed
    graphics.errors += 1
    log.errorf("WebGPU cannot compile a shader: %s", message)
    device_fail("The graphics card cannot run a shader of the game")
    return
  }
  pipeline.handle = handle
  pipeline.state = .Ready
}

ReleaseGraphicsPipeline :: proc(device: ^sdl.GPUDevice, handle: ^sdl.GPUGraphicsPipeline) {
  pipeline := (^Pipeline)(handle)
  if pipeline == nil {
    return
  }
  wgpu.PipelineLayoutRelease(pipeline.layout)
  wgpu.BindGroupLayoutRelease(pipeline.textures)
  if pipeline.inputs != nil {
    wgpu.BindGroupLayoutRelease(pipeline.inputs)
  }
  if pipeline.state == .Compiling {
    pipeline.released = true
    return
  }
  if pipeline.handle != nil {
    wgpu.RenderPipelineRelease(pipeline.handle)
  }
  free(pipeline)
}

@(private = "file")
texture_layout_create :: proc(
  shader: ^Shader,
  stages: wgpu.ShaderStageFlags,
) -> wgpu.BindGroupLayout {
  entries: [MAX_SLOTS * 2]wgpu.BindGroupLayoutEntry
  for slot in 0 ..< shader.samplers {
    linear := slot in shader.slots.linear
    visibility := stages
    if slot in shader.slots.vertex {
      visibility += {.Vertex}
    }
    entries[slot * 2] = {
      binding = u32(slot * 2),
      visibility = visibility,
      texture = {
        sampleType = .Float if linear else .UnfilterableFloat,
        viewDimension = ._2DArray if slot in shader.slots.arrays else ._2D,
      },
    }
    entries[slot * 2 + 1] = {
      binding = u32(slot * 2 + 1),
      visibility = visibility,
      sampler = {type = .Filtering if linear else .NonFiltering},
    }
  }
  return wgpu.DeviceCreateBindGroupLayout(
    graphics.device,
    &{entryCount = uint(shader.samplers * 2), entries = raw_data(entries[:])},
  )
}

AcquireCommandBuffer :: proc(device: ^sdl.GPUDevice) -> ^sdl.GPUCommandBuffer {
  commands := new(Commands)
  commands.encoder = wgpu.DeviceCreateCommandEncoder(graphics.device)
  return (^sdl.GPUCommandBuffer)(commands)
}

SubmitCommandBuffer :: proc(handle: ^sdl.GPUCommandBuffer) -> bool {
  commands := (^Commands)(handle)
  timing_resolve(commands)
  encoder_submit(commands)
  timing_read(commands.timing)
  free(commands)
  return true
}

@(private)
commands_split :: proc(commands: ^Commands) {
  encoder_submit(commands)
  commands.encoder = wgpu.DeviceCreateCommandEncoder(graphics.device)
}

@(private = "file")
encoder_submit :: proc(commands: ^Commands) {
  if commands.uniform_used > 0 {
    wgpu.QueueWriteBuffer(
      graphics.queue,
      graphics.uniforms,
      0,
      raw_data(graphics.uniform_data),
      uint(commands.uniform_used),
    )
  }
  finished := wgpu.CommandEncoderFinish(commands.encoder)
  wgpu.QueueSubmit(graphics.queue, {finished})
  wgpu.CommandBufferRelease(finished)
  wgpu.CommandEncoderRelease(commands.encoder)
}

BeginCopyPass :: proc(commands: ^sdl.GPUCommandBuffer) -> ^sdl.GPUCopyPass {
  return (^sdl.GPUCopyPass)(commands)
}

EndCopyPass :: proc(pass: ^sdl.GPUCopyPass) {
}

UploadToTexture :: proc(
  pass: ^sdl.GPUCopyPass,
  source: sdl.GPUTextureTransferInfo,
  destination: sdl.GPUTextureRegion,
  cycle: bool,
) {
  texture := (^Texture)(destination.texture)
  row := source.pixels_per_row if source.pixels_per_row > 0 else destination.w
  pixel := u32(size_of([4]f32) if texture.format == .RGBA32Float else size_of([4]u8))
  bytes_per_row := row * pixel
  bytes := (^Transfer)(source.transfer_buffer).bytes[source.offset:][:bytes_per_row *
  destination.h]
  wgpu.QueueWriteTexture(
    graphics.queue,
    &{
      texture = texture.handle,
      mipLevel = destination.mip_level,
      origin = {destination.x, destination.y, destination.layer},
    },
    raw_data(bytes),
    len(bytes),
    &{bytesPerRow = bytes_per_row, rowsPerImage = destination.h},
    &{destination.w, destination.h, 1},
  )
}

UploadToBuffer :: proc(
  pass: ^sdl.GPUCopyPass,
  source: sdl.GPUTransferBufferLocation,
  destination: sdl.GPUBufferRegion,
  cycle: bool,
) {
  size := runtime.align_forward_int(int(destination.size), 4)
  bytes := (^Transfer)(source.transfer_buffer).bytes[source.offset:][:size]
  wgpu.QueueWriteBuffer(
    graphics.queue,
    (^Buffer)(destination.buffer).handle,
    u64(destination.offset),
    raw_data(bytes),
    uint(size),
  )
}

GenerateMipmaps :: proc(handle: ^sdl.GPUCommandBuffer, texture: ^sdl.GPUTexture) {
  mipmaps_draw((^Commands)(handle), (^Texture)(texture))
}

PushVertexUniformData :: proc(
  handle: ^sdl.GPUCommandBuffer,
  slot: u32,
  data: rawptr,
  length: u32,
) {
  commands := (^Commands)(handle)
  commands.vertex = uniform_push(commands, slice.bytes_from_ptr(data, int(length)))
}

PushFragmentUniformData :: proc(
  handle: ^sdl.GPUCommandBuffer,
  slot: u32,
  data: rawptr,
  length: u32,
) {
  commands := (^Commands)(handle)
  commands.fragment = uniform_push(commands, slice.bytes_from_ptr(data, int(length)))
}

@(private)
uniform_push :: proc(commands: ^Commands, bytes: []u8) -> (offset: u32) {
  assert(len(bytes) <= UNIFORM_WINDOW, "UNIFORM_WINDOW is too small")
  assert(
    commands.uniform_used + UNIFORM_WINDOW <= UNIFORM_CAPACITY,
    "UNIFORM_CAPACITY is too small",
  )
  start := commands.uniform_used
  copy(graphics.uniform_data[start:], bytes)
  commands.uniform_used += runtime.align_forward_int(len(bytes), UNIFORM_STEP)
  return u32(start)
}

BeginRenderPass :: proc(
  handle: ^sdl.GPUCommandBuffer,
  colors: [^]sdl.GPUColorTargetInfo,
  color_count: u32,
  depth: ^sdl.GPUDepthStencilTargetInfo,
) -> ^sdl.GPURenderPass {
  commands := (^Commands)(handle)
  attachments := make([]wgpu.RenderPassColorAttachment, color_count, context.temp_allocator)
  for &attachment, index in attachments {
    color := colors[index]
    clear := color.clear_color
    attachment = {
      view       = (^Texture)(color.texture).view,
      depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
      loadOp     = .Load if color.load_op == .LOAD else .Clear,
      storeOp    = .Store,
      clearValue = {f64(clear.r), f64(clear.g), f64(clear.b), f64(clear.a)},
    }
  }
  depth_attachment: wgpu.RenderPassDepthStencilAttachment
  if depth != nil {
    depth_attachment = {
      view            = (^Texture)(depth.texture).view,
      depthLoadOp     = .Clear,
      depthStoreOp    = .Discard,
      depthClearValue = depth.clear_depth,
    }
  }
  writes: wgpu.PassTimestampWrites
  commands.pass = wgpu.CommandEncoderBeginRenderPass(
    commands.encoder,
    &{
      colorAttachmentCount = uint(color_count),
      colorAttachments = raw_data(attachments),
      depthStencilAttachment = &depth_attachment if depth != nil else nil,
      timestampWrites = timing_begin(commands, &writes),
    },
  )
  return (^sdl.GPURenderPass)(commands)
}

EndRenderPass :: proc(handle: ^sdl.GPURenderPass) {
  commands := (^Commands)(handle)
  wgpu.RenderPassEncoderEnd(commands.pass)
  wgpu.RenderPassEncoderRelease(commands.pass)
  commands.pass = nil
  commands.pipeline = nil
}

BindGraphicsPipeline :: proc(handle: ^sdl.GPURenderPass, pipeline: ^sdl.GPUGraphicsPipeline) {
  commands := (^Commands)(handle)
  commands.pipeline = (^Pipeline)(pipeline)
  wgpu.RenderPassEncoderSetPipeline(commands.pass, commands.pipeline.handle)
  wgpu.RenderPassEncoderSetBindGroup(commands.pass, 0, graphics.empty_group)
  wgpu.RenderPassEncoderSetBindGroup(commands.pass, 1, graphics.uniform_group, {commands.vertex})
  wgpu.RenderPassEncoderSetBindGroup(commands.pass, 3, graphics.uniform_group, {commands.fragment})
}

SetScissor :: proc(handle: ^sdl.GPURenderPass, area: sdl.Rect) {
  commands := (^Commands)(handle)
  wgpu.RenderPassEncoderSetScissorRect(
    commands.pass,
    u32(area.x),
    u32(area.y),
    u32(area.w),
    u32(area.h),
  )
}

BindVertexBuffers :: proc(
  handle: ^sdl.GPURenderPass,
  first: u32,
  bindings: [^]sdl.GPUBufferBinding,
  count: u32,
) {
  commands := (^Commands)(handle)
  for binding, index in bindings[:count] {
    buffer := (^Buffer)(binding.buffer)
    wgpu.RenderPassEncoderSetVertexBuffer(
      commands.pass,
      first + u32(index),
      buffer.handle,
      u64(binding.offset),
      u64(buffer.size - int(binding.offset)),
    )
  }
}

BindIndexBuffer :: proc(
  handle: ^sdl.GPURenderPass,
  binding: sdl.GPUBufferBinding,
  size: sdl.GPUIndexElementSize,
) {
  buffer := (^Buffer)(binding.buffer)
  wgpu.RenderPassEncoderSetIndexBuffer(
    (^Commands)(handle).pass,
    buffer.handle,
    .Uint32 if size == ._32BIT else .Uint16,
    u64(binding.offset),
    u64(buffer.size - int(binding.offset)),
  )
}

BindVertexSamplers :: proc(
  handle: ^sdl.GPURenderPass,
  first: u32,
  bindings: [^]sdl.GPUTextureSamplerBinding,
  count: u32,
) {
  commands := (^Commands)(handle)
  samplers_bind(commands, 0, commands.pipeline.inputs, first, bindings, count)
}

BindFragmentSamplers :: proc(
  handle: ^sdl.GPURenderPass,
  first: u32,
  bindings: [^]sdl.GPUTextureSamplerBinding,
  count: u32,
) {
  commands := (^Commands)(handle)
  samplers_bind(commands, 2, commands.pipeline.textures, first, bindings, count)
}

@(private = "file")
samplers_bind :: proc(
  commands: ^Commands,
  group_index: u32,
  layout: wgpu.BindGroupLayout,
  first: u32,
  bindings: [^]sdl.GPUTextureSamplerBinding,
  count: u32,
) {
  entries: [MAX_SLOTS * 2]wgpu.BindGroupEntry
  for binding, index in bindings[:count] {
    slot := first + u32(index)
    entries[index * 2] = {
      binding     = slot * 2,
      textureView = (^Texture)(binding.texture).view,
    }
    entries[index * 2 + 1] = {
      binding = slot * 2 + 1,
      sampler = (^Sampler)(binding.sampler).handle,
    }
  }
  group := wgpu.DeviceCreateBindGroup(
    graphics.device,
    &{layout = layout, entryCount = uint(count * 2), entries = raw_data(entries[:])},
  )
  wgpu.RenderPassEncoderSetBindGroup(commands.pass, group_index, group)
  wgpu.BindGroupRelease(group)
}

DrawPrimitives :: proc(
  handle: ^sdl.GPURenderPass,
  vertices, instances, first_vertex, first_instance: u32,
) {
  wgpu.RenderPassEncoderDraw(
    (^Commands)(handle).pass,
    vertices,
    instances,
    first_vertex,
    first_instance,
  )
}

DrawIndexedPrimitives :: proc(
  handle: ^sdl.GPURenderPass,
  indices, instances, first_index: u32,
  first_vertex: i32,
  first_instance: u32,
) {
  wgpu.RenderPassEncoderDrawIndexed(
    (^Commands)(handle).pass,
    indices,
    instances,
    first_index,
    first_vertex,
    first_instance,
  )
}

@(private = "file")
blend_state :: proc(state: sdl.GPUColorTargetBlendState) -> wgpu.BlendState {
  assert(state.color_blend_op == .ADD && state.alpha_blend_op == .ADD, "Only ADD can blend")
  return {
    color = {
      operation = .Add,
      srcFactor = blend_factor(state.src_color_blendfactor),
      dstFactor = blend_factor(state.dst_color_blendfactor),
    },
    alpha = {
      operation = .Add,
      srcFactor = blend_factor(state.src_alpha_blendfactor),
      dstFactor = blend_factor(state.dst_alpha_blendfactor),
    },
  }
}

@(private = "file")
blend_factor :: proc(factor: sdl.GPUBlendFactor) -> wgpu.BlendFactor {
  #partial switch factor {
  case .ZERO:
    return .Zero
  case .ONE:
    return .One
  case .SRC_ALPHA:
    return .SrcAlpha
  case .DST_COLOR:
    return .Dst
  case .ONE_MINUS_SRC_ALPHA:
    return .OneMinusSrcAlpha
  }
  panic("The blend factor has no name in WebGPU")
}

@(private)
texture_format :: proc(format: sdl.GPUTextureFormat) -> wgpu.TextureFormat {
  #partial switch format {
  case .R8G8B8A8_UNORM:
    return .RGBA8Unorm
  case .R16G16B16A16_FLOAT:
    return .RGBA16Float
  case .R32G32B32A32_FLOAT:
    return .RGBA32Float
  case .R32_FLOAT:
    return .R32Float
  case .R16G16_FLOAT:
    return .RG16Float
  case .D32_FLOAT:
    return .Depth32Float
  }
  log.panicf("The renderer does not know the texture format %v", format)
}

@(private = "file")
vertex_format :: proc(format: sdl.GPUVertexElementFormat) -> wgpu.VertexFormat {
  #partial switch format {
  case .FLOAT2:
    return .Float32x2
  case .FLOAT3:
    return .Float32x3
  case .FLOAT4:
    return .Float32x4
  case .BYTE4_NORM:
    return .Snorm8x4
  case .UBYTE4_NORM:
    return .Unorm8x4
  case .UINT:
    return .Uint32
  }
  log.panicf("The renderer does not know the vertex format %v", format)
}

@(private = "file")
address_mode :: proc(mode: sdl.GPUSamplerAddressMode) -> wgpu.AddressMode {
  #partial switch mode {
  case .REPEAT:
    return .Repeat
  case .MIRRORED_REPEAT:
    return .MirrorRepeat
  }
  return .ClampToEdge
}

package gpu

import "core:log"
import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private)
Blit :: struct {
  layout:          wgpu.BindGroupLayout,
  pipeline_layout: wgpu.PipelineLayout,
  module:          wgpu.ShaderModule,
  surface:         wgpu.RenderPipeline,
  picture:         wgpu.RenderPipeline,
  nearest:         wgpu.Sampler,
  linear:          wgpu.Sampler,
}

@(private = "file")
Area :: struct {
  offset: [2]f32,
  scale:  [2]f32,
}

@(private = "file")
CODE :: #load("blit.wgsl", string)

@(private)
blit_create :: proc(blit: ^Blit) {
  entries := [?]wgpu.BindGroupLayoutEntry {
    {
      binding = 0,
      visibility = {.Vertex},
      buffer = {type = .Uniform, hasDynamicOffset = true, minBindingSize = size_of(Area)},
    },
    {binding = 1, visibility = {.Fragment}, texture = {sampleType = .Float, viewDimension = ._2D}},
    {binding = 2, visibility = {.Fragment}, sampler = {type = .Filtering}},
  }
  blit.layout = wgpu.DeviceCreateBindGroupLayout(
    graphics.device,
    &{entryCount = len(entries), entries = raw_data(entries[:])},
  )
  blit.pipeline_layout = wgpu.DeviceCreatePipelineLayout(
    graphics.device,
    &{bindGroupLayoutCount = 1, bindGroupLayouts = &blit.layout},
  )
  blit.module = module_create(CODE)
  blit.surface = blit_pipeline(blit, graphics.surface_format)
  blit.picture = blit_pipeline(blit, .RGBA8Unorm)
  blit.nearest = wgpu.DeviceCreateSampler(
    graphics.device,
    &{
      addressModeU = .ClampToEdge,
      addressModeV = .ClampToEdge,
      addressModeW = .ClampToEdge,
      magFilter = .Nearest,
      minFilter = .Nearest,
      mipmapFilter = .Nearest,
      maxAnisotropy = 1,
    },
  )
  blit.linear = wgpu.DeviceCreateSampler(
    graphics.device,
    &{
      addressModeU = .ClampToEdge,
      addressModeV = .ClampToEdge,
      addressModeW = .ClampToEdge,
      magFilter = .Linear,
      minFilter = .Linear,
      mipmapFilter = .Nearest,
      maxAnisotropy = 1,
    },
  )
}

@(private)
blit_destroy :: proc(blit: ^Blit) {
  wgpu.SamplerRelease(blit.nearest)
  wgpu.SamplerRelease(blit.linear)
  wgpu.RenderPipelineRelease(blit.surface)
  wgpu.RenderPipelineRelease(blit.picture)
  wgpu.ShaderModuleRelease(blit.module)
  wgpu.PipelineLayoutRelease(blit.pipeline_layout)
  wgpu.BindGroupLayoutRelease(blit.layout)
}

Surface_Result :: enum {
  Ready,
  Skipped,
  Failed,
}

surface_acquire :: proc(size: [2]int) -> Surface_Result {
  if graphics.state == .Failed {
    return .Failed
  }
  if graphics.surface_size != size {
    surface_configure(size)
  }
  current := wgpu.SurfaceGetCurrentTexture(graphics.surface)
  when ODIN_OS == .JS {
    current.status = .SuccessOptimal if current.texture != nil else .Error
  }
  switch current.status {
  case .SuccessOptimal, .SuccessSuboptimal:
    graphics.window_texture = current.texture
    graphics.window_view = wgpu.TextureCreateView(current.texture)
    return .Ready
  case .Outdated, .Lost:
    graphics.surface_size = {}
  case .Timeout, .Occluded:
  case .Error:
    log.error("WebGPU cannot get a window picture")
    return .Failed
  }
  if current.texture != nil {
    wgpu.TextureRelease(current.texture)
  }
  return .Skipped
}

surface_present :: proc() -> bool {
  presented := wgpu.SurfacePresent(graphics.surface) == .Success when ODIN_OS != .JS else true
  wgpu.TextureViewRelease(graphics.window_view)
  wgpu.TextureRelease(graphics.window_texture)
  graphics.window_view = nil
  graphics.window_texture = nil
  return presented
}

@(private = "file")
surface_configure :: proc(size: [2]int) {
  wgpu.SurfaceConfigure(
    graphics.surface,
    &{
      device = graphics.device,
      format = graphics.surface_format,
      usage = {.RenderAttachment},
      width = u32(size.x),
      height = u32(size.y),
      alphaMode = .Opaque when ODIN_OS == .JS else .Auto,
      presentMode = .Fifo,
    },
  )
  graphics.surface_size = size
}

picture_show :: proc(
  handle: ^sdl.GPUCommandBuffer,
  picture, target: ^sdl.GPUTexture,
  source, output: sdl.Rect,
  background: [4]f32,
) {
  pipeline := graphics.blit.surface
  view := graphics.window_view
  if target != nil {
    pipeline = graphics.blit.picture
    view = (^Texture)(target).view
  }
  texture := (^Texture)(picture)
  size := [2]f32{f32(texture.size.x), f32(texture.size.y)}
  area := Area {
    offset = [2]f32{f32(source.x), f32(source.y)} / size,
    scale  = [2]f32{f32(source.w), f32(source.h)} / size,
  }
  blit_draw(
    (^Commands)(handle),
    pipeline,
    texture.view,
    view,
    graphics.blit.nearest,
    area,
    output,
    background,
  )
}

@(private)
mipmaps_draw :: proc(commands: ^Commands, texture: ^Texture) {
  for layer in 0 ..< texture.layers {
    for level in 1 ..< texture.levels {
      source := mipmap_view(texture, layer, level - 1)
      target := mipmap_view(texture, layer, level)
      size := i32(max(texture.size.x >> uint(level), 1))
      blit_draw(
        commands,
        graphics.blit.picture,
        source,
        target,
        graphics.blit.linear,
        {scale = {1, 1}},
        {0, 0, size, size},
        {},
      )
      wgpu.TextureViewRelease(source)
      wgpu.TextureViewRelease(target)
    }
  }
}

@(private = "file")
mipmap_view :: proc(texture: ^Texture, layer, level: int) -> wgpu.TextureView {
  return wgpu.TextureCreateView(
    texture.handle,
    &{
      format = texture.format,
      dimension = ._2D,
      baseMipLevel = u32(level),
      mipLevelCount = 1,
      baseArrayLayer = u32(layer),
      arrayLayerCount = 1,
    },
  )
}

@(private = "file")
blit_draw :: proc(
  commands: ^Commands,
  pipeline: wgpu.RenderPipeline,
  source, target: wgpu.TextureView,
  sampler: wgpu.Sampler,
  area: Area,
  output: sdl.Rect,
  background: [4]f32,
) {
  area := area
  offset := uniform_push(commands, (cast([^]u8)&area)[:size_of(Area)])
  entries := [?]wgpu.BindGroupEntry {
    {binding = 0, buffer = graphics.uniforms, size = size_of(Area)},
    {binding = 1, textureView = source},
    {binding = 2, sampler = sampler},
  }
  group := wgpu.DeviceCreateBindGroup(
    graphics.device,
    &{layout = graphics.blit.layout, entryCount = len(entries), entries = raw_data(entries[:])},
  )
  defer wgpu.BindGroupRelease(group)
  attachment := wgpu.RenderPassColorAttachment {
    view       = target,
    depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
    loadOp     = .Clear,
    storeOp    = .Store,
    clearValue = {f64(background.r), f64(background.g), f64(background.b), f64(background.a)},
  }
  writes: wgpu.PassTimestampWrites
  pass := wgpu.CommandEncoderBeginRenderPass(
    commands.encoder,
    &{
      colorAttachmentCount = 1,
      colorAttachments = &attachment,
      timestampWrites = timing_begin(commands, &writes),
    },
  )
  wgpu.RenderPassEncoderSetPipeline(pass, pipeline)
  wgpu.RenderPassEncoderSetBindGroup(pass, 0, group, {offset})
  wgpu.RenderPassEncoderSetViewport(
    pass,
    f32(output.x),
    f32(output.y),
    f32(output.w),
    f32(output.h),
    0,
    1,
  )
  wgpu.RenderPassEncoderDraw(pass, 3, 1, 0, 0)
  wgpu.RenderPassEncoderEnd(pass)
  wgpu.RenderPassEncoderRelease(pass)
}

@(private = "file")
blit_pipeline :: proc(blit: ^Blit, format: wgpu.TextureFormat) -> wgpu.RenderPipeline {
  target := wgpu.ColorTargetState {
    format    = format,
    writeMask = wgpu.ColorWriteMaskFlags_All,
  }
  return wgpu.DeviceCreateRenderPipeline(
    graphics.device,
    &{
      layout = blit.pipeline_layout,
      vertex = {module = blit.module, entryPoint = "vertex_main"},
      primitive = {topology = .TriangleList, frontFace = .CCW, cullMode = .None},
      multisample = {count = 1, mask = max(u32)},
      fragment = &{
        module = blit.module,
        entryPoint = "fragment_main",
        targetCount = 1,
        targets = &target,
      },
    },
  )
}

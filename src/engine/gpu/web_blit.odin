#+build js
package gpu

import sdl "vendor:sdl3"
import "vendor:wgpu"

@(private)
Blit :: struct {
  layout:          wgpu.BindGroupLayout,
  pipeline_layout: wgpu.PipelineLayout,
  module:          wgpu.ShaderModule,
  surface:         wgpu.RenderPipeline,
  mipmap:          wgpu.RenderPipeline,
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
    web.device,
    &{entryCount = len(entries), entries = raw_data(entries[:])},
  )
  blit.pipeline_layout = wgpu.DeviceCreatePipelineLayout(
    web.device,
    &{bindGroupLayoutCount = 1, bindGroupLayouts = &blit.layout},
  )
  blit.module = module_create(CODE)
  blit.surface = blit_pipeline(blit, web.surface_format)
  blit.mipmap = blit_pipeline(blit, .RGBA8Unorm)
  blit.nearest = wgpu.DeviceCreateSampler(
    web.device,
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
    web.device,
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

surface_begin :: proc(size: [2]int) -> ^sdl.GPUCommandBuffer {
  if web.surface_size != size {
    wgpu.SurfaceConfigure(
      web.surface,
      &{
        device = web.device,
        format = web.surface_format,
        usage = {.RenderAttachment},
        width = u32(size.x),
        height = u32(size.y),
        alphaMode = .Opaque,
        presentMode = .Fifo,
      },
    )
    web.surface_size = size
  }
  return AcquireCommandBuffer(device_handle())
}

surface_show :: proc(
  handle: ^sdl.GPUCommandBuffer,
  picture: ^sdl.GPUTexture,
  source, output: sdl.Rect,
  background: [4]f32,
) {
  target := wgpu.SurfaceGetCurrentTexture(web.surface)
  view := wgpu.TextureCreateView(target.texture)
  defer wgpu.TextureRelease(target.texture)
  defer wgpu.TextureViewRelease(view)
  texture := (^Texture)(picture)
  size := [2]f32{f32(texture.size.x), f32(texture.size.y)}
  area := Area {
    offset = [2]f32{f32(source.x), f32(source.y)} / size,
    scale  = [2]f32{f32(source.w), f32(source.h)} / size,
  }
  blit_draw(
    (^Commands)(handle),
    web.blit.surface,
    texture.view,
    view,
    web.blit.nearest,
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
        web.blit.mipmap,
        source,
        target,
        web.blit.linear,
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
    {binding = 0, buffer = web.uniforms, size = size_of(Area)},
    {binding = 1, textureView = source},
    {binding = 2, sampler = sampler},
  }
  group := wgpu.DeviceCreateBindGroup(
    web.device,
    &{layout = web.blit.layout, entryCount = len(entries), entries = raw_data(entries[:])},
  )
  defer wgpu.BindGroupRelease(group)
  attachment := wgpu.RenderPassColorAttachment {
    view       = target,
    depthSlice = wgpu.DEPTH_SLICE_UNDEFINED,
    loadOp     = .Clear,
    storeOp    = .Store,
    clearValue = {f64(background.r), f64(background.g), f64(background.b), f64(background.a)},
  }
  pass := wgpu.CommandEncoderBeginRenderPass(
    commands.encoder,
    &{colorAttachmentCount = 1, colorAttachments = &attachment},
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
    web.device,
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

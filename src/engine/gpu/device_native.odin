#+build !js
package gpu

import "core:fmt"
import "core:log"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"
import "webgpu:wgpu"

ROW_ALIGNMENT :: 256

@(private = "file")
BACKEND :: wgpu.BackendType.Metal when ODIN_OS == .Darwin else wgpu.BackendType.Vulkan

@(private = "file", rodata)
WANTED_FEATURES := [?]wgpu.FeatureName{.TimestampQuery, .TextureAdapterSpecificFormatFeatures}

device_open :: proc(window: ^sdl.Window) -> bool {
  graphics = {}
  graphics.ctx = context
  extras := wgpu.InstanceExtras {
    chain = {sType = .InstanceExtras},
    flags = {.Debug, .Validation} when ODIN_DEBUG else {},
  }
  graphics.instance = wgpu.CreateInstance(&{nextInChain = &extras})
  if graphics.instance == nil {
    device_fail("Cannot start WebGPU")
    return false
  }
  if window != nil {
    graphics.surface = window_surface_create(graphics.instance, window)
    if graphics.surface == nil {
      device_fail("Cannot connect the graphics card and the window")
      return false
    }
  }
  adapter_request(BACKEND)
  if graphics.adapter == nil {
    adapter_request(.Undefined)
  }
  if graphics.adapter == nil {
    device_fail("Found no graphics card")
    return false
  }
  features: [dynamic; len(WANTED_FEATURES)]wgpu.FeatureName
  for feature in WANTED_FEATURES {
    if wgpu.AdapterHasFeature(graphics.adapter, feature) {
      append(&features, feature)
    }
  }
  rays_queue_watch()
  wgpu.AdapterRequestDevice(
    graphics.adapter,
    &{
      requiredFeatureCount = len(features),
      requiredFeatures = raw_data(features[:]),
      uncapturedErrorCallbackInfo = {callback = on_error},
      deviceLostCallbackInfo = {callback = on_lost},
    },
    {callback = on_device},
  )
  rays_queue_found()
  return graphics.state == .Ready
}

device_close :: proc() {
  if graphics.device != nil {
    device_wait()
    graphics.closing = true
    timer_destroy(&graphics.timer)
    blit_destroy(&graphics.blit)
    wgpu.BindGroupRelease(graphics.uniform_group)
    wgpu.BindGroupRelease(graphics.empty_group)
    wgpu.BindGroupLayoutRelease(graphics.uniform_layout)
    wgpu.BindGroupLayoutRelease(graphics.empty_layout)
    wgpu.BufferRelease(graphics.uniforms)
    delete(graphics.uniform_data)
    if graphics.surface_size != {} {
      wgpu.SurfaceUnconfigure(graphics.surface)
    }
    rays_queue_release()
    wgpu.QueueRelease(graphics.queue)
    wgpu.DeviceRelease(graphics.device)
  }
  if graphics.surface != nil {
    wgpu.SurfaceRelease(graphics.surface)
  }
  window_surface_destroy()
  if graphics.adapter != nil {
    wgpu.AdapterRelease(graphics.adapter)
  }
  if graphics.instance != nil {
    wgpu.InstanceRelease(graphics.instance)
  }
  graphics = {}
}

device_wait :: proc() {
  if graphics.device != nil {
    wgpu.DevicePoll(graphics.device, true)
    rays_collect()
  }
}

device_describe :: proc() -> (gpu, driver: string) {
  info, status := wgpu.AdapterGetInfo(graphics.adapter)
  if status != .Success {
    return "unknown", "unknown"
  }
  defer wgpu.AdapterInfoFreeMembers(info)
  gpu = strings.clone(info.device, context.temp_allocator)
  driver = strings.trim_space(fmt.tprintf("WebGPU %v %s", info.backendType, info.description))
  return
}

picture_read :: proc(
  handle: ^sdl.GPUCommandBuffer,
  picture: ^sdl.GPUTexture,
  pixels: [][4]u8,
) -> bool {
  texture := (^Texture)(picture)
  row := texture.size.x * size_of([4]u8)
  stride := (row + ROW_ALIGNMENT - 1) / ROW_ALIGNMENT * ROW_ALIGNMENT
  size := stride * texture.size.y
  buffer := wgpu.DeviceCreateBuffer(
    graphics.device,
    &{usage = {.CopyDst, .MapRead}, size = u64(size)},
  )
  defer wgpu.BufferRelease(buffer)
  extent := wgpu.Extent3D{u32(texture.size.x), u32(texture.size.y), 1}
  wgpu.CommandEncoderCopyTextureToBuffer(
    (^Commands)(handle).encoder,
    &{texture = texture.handle},
    &{layout = {bytesPerRow = u32(stride), rowsPerImage = extent.height}, buffer = buffer},
    &extent,
  )
  SubmitCommandBuffer(handle)
  mapped: bool
  wgpu.BufferMapAsync(buffer, {.Read}, 0, uint(size), {callback = on_mapped, userdata1 = &mapped})
  device_wait()
  if !mapped {
    log.error("WebGPU cannot read the picture")
    return false
  }
  bytes := wgpu.BufferGetConstMappedRange(buffer, 0, uint(size))
  target := slice.to_bytes(pixels)
  for y in 0 ..< texture.size.y {
    copy(target[y * row:][:row], bytes[y * stride:][:row])
  }
  wgpu.BufferUnmap(buffer)
  return true
}

@(private = "file")
adapter_request :: proc(backend: wgpu.BackendType) {
  wgpu.InstanceRequestAdapter(
    graphics.instance,
    &{
      compatibleSurface = graphics.surface,
      powerPreference = .HighPerformance,
      backendType = backend,
    },
    {callback = on_adapter},
  )
}

@(private = "file")
on_adapter :: proc "c" (
  status: wgpu.RequestAdapterStatus,
  adapter: wgpu.Adapter,
  message: string,
  _, _: rawptr,
) {
  if status == .Success {
    graphics.adapter = adapter
  }
}

@(private = "file")
on_device :: proc "c" (
  status: wgpu.RequestDeviceStatus,
  device: wgpu.Device,
  message: string,
  _, _: rawptr,
) {
  context = graphics.ctx
  if status != .Success || device == nil {
    log.errorf("WebGPU: %s", message)
    device_fail("Cannot start the graphics card")
    return
  }
  device_start(device)
  timer_create(&graphics.timer)
}

@(private = "file")
on_lost :: proc "c" (
  device: ^wgpu.Device,
  reason: wgpu.DeviceLostReason,
  message: string,
  _, _: rawptr,
) {
  if graphics.closing {
    return
  }
  context = graphics.ctx
  log.errorf("WebGPU lost the graphics card: %v: %s", reason, message)
  device_fail("The graphics card stopped")
}

@(private = "file")
on_mapped :: proc "c" (status: wgpu.MapAsyncStatus, message: string, user_data, _: rawptr) {
  (^bool)(user_data)^ = status == .Success
}

@(private)
pipeline_build :: proc(pipeline: ^Pipeline, descriptor: ^wgpu.RenderPipelineDescriptor) {
  errors := graphics.errors
  handle := wgpu.DeviceCreateRenderPipeline(graphics.device, descriptor)
  pipeline_finish(pipeline, handle, handle != nil && graphics.errors == errors, "see above")
}

@(private)
compute_pipeline_build :: proc(
  pipeline: ^Compute_Pipeline,
  descriptor: ^wgpu.ComputePipelineDescriptor,
) {
  errors := graphics.errors
  handle := wgpu.DeviceCreateComputePipeline(graphics.device, descriptor)
  ok := handle != nil && graphics.errors == errors
  compute_pipeline_finish(pipeline, handle, ok, "see above")
}

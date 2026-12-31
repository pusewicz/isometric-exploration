#+build js
package gpu

import "webgpu:wgpu"

device_request :: proc(canvas: string) {
  graphics.ctx = context
  graphics.instance = wgpu.CreateInstance()
  if graphics.instance == nil {
    device_fail("The browser has no WebGPU")
    return
  }
  selector := wgpu.SurfaceSourceCanvasHTMLSelector {
    sType    = .SurfaceSourceCanvasHTMLSelector,
    selector = canvas,
  }
  graphics.surface = wgpu.InstanceCreateSurface(graphics.instance, &{nextInChain = &selector})
  wgpu.InstanceRequestAdapter(
    graphics.instance,
    &{compatibleSurface = graphics.surface, powerPreference = .HighPerformance},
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
  context = graphics.ctx
  if status != .Success || adapter == nil {
    device_fail("The browser found no graphics card for WebGPU")
    return
  }
  graphics.adapter = adapter
  wgpu.AdapterRequestDevice(
    adapter,
    &{uncapturedErrorCallbackInfo = {callback = on_error}},
    {callback = on_device},
  )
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
    device_fail("The browser could not start WebGPU")
    return
  }
  device_start(device)
}

@(private)
pipeline_build :: proc(pipeline: ^Pipeline, descriptor: ^wgpu.RenderPipelineDescriptor) {
  wgpu.DeviceCreateRenderPipelineAsync(
    graphics.device,
    descriptor,
    {callback = on_pipeline, userdata1 = pipeline},
  )
}

@(private = "file")
on_pipeline :: proc "c" (
  status: wgpu.CreatePipelineAsyncStatus,
  handle: wgpu.RenderPipeline,
  message: string,
  user_data, _: rawptr,
) {
  context = graphics.ctx
  pipeline_finish((^Pipeline)(user_data), handle, status == .Success, message)
}

@(private)
compute_pipeline_build :: proc(
  pipeline: ^Compute_Pipeline,
  descriptor: ^wgpu.ComputePipelineDescriptor,
) {
  wgpu.DeviceCreateComputePipelineAsync(
    graphics.device,
    descriptor,
    {callback = on_compute_pipeline, userdata1 = pipeline},
  )
}

@(private = "file")
on_compute_pipeline :: proc "c" (
  status: wgpu.CreatePipelineAsyncStatus,
  handle: wgpu.ComputePipeline,
  message: string,
  user_data, _: rawptr,
) {
  context = graphics.ctx
  pipeline := (^Compute_Pipeline)(user_data)
  compute_pipeline_finish(pipeline, handle, status == .Success, message)
}

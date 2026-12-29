package gpu

import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private = "file")
view: sdl.MetalView

@(private)
window_surface_create :: proc(instance: wgpu.Instance, window: ^sdl.Window) -> wgpu.Surface {
  view = sdl.Metal_CreateView(window)
  if view == nil {
    return nil
  }
  source := wgpu.SurfaceSourceMetalLayer {
    chain = {sType = .SurfaceSourceMetalLayer},
    layer = sdl.Metal_GetLayer(view),
  }
  return wgpu.InstanceCreateSurface(instance, &{nextInChain = &source})
}

@(private)
window_surface_destroy :: proc() {
  if view != nil {
    sdl.Metal_DestroyView(view)
    view = nil
  }
}

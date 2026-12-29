package gpu

import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private)
window_surface_create :: proc(instance: wgpu.Instance, window: ^sdl.Window) -> wgpu.Surface {
  properties := sdl.GetWindowProperties(window)
  switch sdl.GetCurrentVideoDriver() {
  case "wayland":
    source := wgpu.SurfaceSourceWaylandSurface {
      chain = {sType = .SurfaceSourceWaylandSurface},
      display = sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_WAYLAND_DISPLAY_POINTER, nil),
      surface = sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_WAYLAND_SURFACE_POINTER, nil),
    }
    return wgpu.InstanceCreateSurface(instance, &{nextInChain = &source})
  case "x11":
    source := wgpu.SurfaceSourceXlibWindow {
      chain = {sType = .SurfaceSourceXlibWindow},
      display = sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_X11_DISPLAY_POINTER, nil),
      window = u64(sdl.GetNumberProperty(properties, sdl.PROP_WINDOW_X11_WINDOW_NUMBER, 0)),
    }
    return wgpu.InstanceCreateSurface(instance, &{nextInChain = &source})
  }
  return nil
}

@(private)
window_surface_destroy :: proc() {
}

package gpu

import sdl "vendor:sdl3"
import "webgpu:wgpu"

@(private)
window_surface_create :: proc(instance: wgpu.Instance, window: ^sdl.Window) -> wgpu.Surface {
  properties := sdl.GetWindowProperties(window)
  source := wgpu.SurfaceSourceWindowsHWND {
    chain = {sType = .SurfaceSourceWindowsHWND},
    hinstance = sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_WIN32_INSTANCE_POINTER, nil),
    hwnd = sdl.GetPointerProperty(properties, sdl.PROP_WINDOW_WIN32_HWND_POINTER, nil),
  }
  return wgpu.InstanceCreateSurface(instance, &{nextInChain = &source})
}

@(private)
window_surface_destroy :: proc() {
}

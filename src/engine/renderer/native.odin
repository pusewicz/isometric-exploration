#+build !js
package renderer

import sdl "vendor:sdl3"

import "engine:gpu"

renderer_init :: proc(renderer: ^Renderer, window: ^sdl.Window) -> bool {
  if !gpu.device_open(window) {
    return report(gpu.device_failure())
  }
  renderer.device = gpu.device_handle()
  return true
}

renderer_wait :: proc() {
  gpu.device_wait()
}

renderer_destroy :: proc(renderer: ^Renderer) {
  gpu.device_close()
  renderer^ = {}
}

renderer_describe :: proc() -> (gpu_name, driver: string) {
  return gpu.device_describe()
}

capture_begin :: proc(renderer: ^Renderer, size: [2]int) -> (target: Target, ok: bool) {
  target.size = size
  target.output = texture_create(renderer, size, {.COLOR_TARGET}) or_return
  target.commands = gpu.AcquireCommandBuffer(renderer.device)
  return target, true
}

capture_end :: proc(
  renderer: ^Renderer,
  target: ^Target,
  allocator := context.allocator,
) -> (
  image: Image,
  ok: bool,
) {
  defer gpu.ReleaseTexture(renderer.device, target.output)
  image.size = target.size
  image.pixels = make([][4]u8, target.size.x * target.size.y, allocator)
  if !gpu.picture_read(target.commands, target.output, image.pixels) {
    delete(image.pixels, allocator)
    return {}, false
  }
  return image, true
}

capture_discard :: proc(renderer: ^Renderer, target: ^Target) -> bool {
  defer gpu.ReleaseTexture(renderer.device, target.output)
  return submit(target.commands)
}

#+build js
package renderer

import "core:image/png"
import "core:log"
import "core:slice"
import sdl "vendor:sdl3"

import "engine:gpu"

Image :: struct {
  size:   [2]int,
  pixels: [][4]u8,
}

Renderer :: struct {
  device: ^sdl.GPUDevice,
}

Target :: struct {
  commands: ^sdl.GPUCommandBuffer,
  size:     [2]int,
}

renderer_init :: proc(renderer: ^Renderer) {
  renderer.device = gpu.device_handle()
}

window_begin :: proc(renderer: ^Renderer, size: [2]int) -> Target {
  return {commands = gpu.surface_begin(size), size = size}
}

window_end :: proc(target: ^Target) -> bool {
  return submit(target.commands)
}

target_show :: proc(
  target: ^Target,
  picture: ^sdl.GPUTexture,
  source, output: sdl.Rect,
  background: [4]f32,
) {
  gpu.surface_show(target.commands, picture, source, output, background)
}

image_decode :: proc(file: []u8, allocator := context.allocator) -> (result: Image, ok: bool) {
  decoded, error := png.load_from_bytes(file, {.alpha_add_if_missing}, context.temp_allocator)
  if error != nil {
    log.errorf("Cannot read a PNG picture: %v", error)
    return {}, false
  }
  if decoded.depth != 8 || decoded.channels != 4 {
    log.errorf("A PNG picture has %d channels of %d bits", decoded.channels, decoded.depth)
    return {}, false
  }
  result.size = {decoded.width, decoded.height}
  pixels := decoded.pixels[:]
  result.pixels = slice.clone(slice.reinterpret([][4]u8, pixels), allocator)
  return result, true
}

@(private)
submit :: proc(commands: ^sdl.GPUCommandBuffer) -> bool {
  return gpu.SubmitCommandBuffer(commands)
}

report :: proc(message: string, location := #caller_location) -> bool {
  log.error(message, location = location)
  return false
}

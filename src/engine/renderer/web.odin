#+build js
package renderer

import "core:image/png"
import "core:log"
import "core:slice"

import "engine:gpu"

renderer_init :: proc(renderer: ^Renderer) {
  renderer.device = gpu.device_handle()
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

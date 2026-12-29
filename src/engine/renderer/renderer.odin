package renderer

import "core:log"
import sdl "vendor:sdl3"

import "engine:gpu"

Result :: gpu.Surface_Result

Image :: struct {
  size:   [2]int,
  pixels: [][4]u8,
}

Renderer :: struct {
  device: ^sdl.GPUDevice,
}

Target :: struct {
  commands: ^sdl.GPUCommandBuffer,
  output:   ^sdl.GPUTexture,
  size:     [2]int,
}

window_begin :: proc(renderer: ^Renderer, size: [2]int) -> (target: Target, result: Result) {
  result = gpu.surface_acquire(size)
  if result != .Ready {
    return {}, result
  }
  return {commands = gpu.AcquireCommandBuffer(renderer.device), size = size}, .Ready
}

window_end :: proc(target: ^Target) -> bool {
  submitted := submit(target.commands)
  return gpu.surface_present() && submitted
}

target_show :: proc(
  target: ^Target,
  picture: ^sdl.GPUTexture,
  source, output: sdl.Rect,
  background: [4]f32,
) {
  gpu.picture_show(target.commands, picture, target.output, source, output, background)
}

renderer_faults :: proc() -> int {
  return gpu.device_errors()
}

@(private)
submit :: proc(commands: ^sdl.GPUCommandBuffer) -> bool {
  return gpu.SubmitCommandBuffer(commands)
}

report :: proc(message: string, location := #caller_location) -> bool {
  log.error(message, location = location)
  return false
}

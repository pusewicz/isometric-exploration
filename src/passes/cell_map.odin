package passes

import "core:slice"
import sdl "vendor:sdl3"

import "engine:gpu"
import "engine:renderer"

@(private)
Cell_Map :: struct {
  size:    [2]int,
  texture: ^sdl.GPUTexture,
  sampler: ^sdl.GPUSampler,
  stream:  renderer.Stream,
}

@(private)
cell_map_init :: proc(cells: ^Cell_Map, base: ^renderer.Renderer, size: [2]int) -> bool {
  cells.size = size
  bytes := size.x * size.y * size_of([4]u8)
  cells.stream = renderer.stream_create(base, {.VERTEX}, bytes) or_return
  cells.sampler = sampler_create(base, .LINEAR, .CLAMP_TO_EDGE) or_return
  cells.texture = renderer.texture_create(base, size, {.SAMPLER}) or_return
  return true
}

@(private)
cell_map_destroy :: proc(cells: ^Cell_Map, base: ^renderer.Renderer) {
  gpu.ReleaseTexture(base.device, cells.texture)
  gpu.ReleaseSampler(base.device, cells.sampler)
  renderer.stream_destroy(base, &cells.stream)
}

@(private)
cell_map_upload :: proc(
  cells: ^Cell_Map,
  base: ^renderer.Renderer,
  commands: ^sdl.GPUCommandBuffer,
  source: [][4]u8,
) -> bool {
  mapped := renderer.stream_map(base, &cells.stream) or_return
  copy(mapped, slice.to_bytes(source))
  gpu.UnmapTransferBuffer(base.device, cells.stream.transfer)
  pass := gpu.BeginCopyPass(commands)
  gpu.UploadToTexture(
    pass,
    {transfer_buffer = cells.stream.transfer},
    {texture = cells.texture, w = u32(cells.size.x), h = u32(cells.size.y), d = 1},
    true,
  )
  gpu.EndCopyPass(pass)
  return true
}

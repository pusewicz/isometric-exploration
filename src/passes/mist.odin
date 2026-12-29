package passes

import "core:slice"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"
import "engine:renderer"

@(private)
Mist_Map :: struct {
  texture: ^sdl.GPUTexture,
  sampler: ^sdl.GPUSampler,
  stream:  renderer.Stream,
}

@(private)
mist_map_init :: proc(mist: ^Mist_Map, base: ^renderer.Renderer) -> bool {
  size := shared.MIST_CELLS * size_of([4]u8)
  mist.stream = renderer.stream_create(base, {.VERTEX}, size) or_return
  mist.sampler = sampler_create(base, .LINEAR, .CLAMP_TO_EDGE) or_return
  mist.texture = renderer.texture_create(base, shared.MIST_SIZE, {.SAMPLER}) or_return
  return true
}

@(private)
mist_map_destroy :: proc(mist: ^Mist_Map, base: ^renderer.Renderer) {
  gpu.ReleaseTexture(base.device, mist.texture)
  gpu.ReleaseSampler(base.device, mist.sampler)
  renderer.stream_destroy(base, &mist.stream)
}

@(private)
mist_map_upload :: proc(
  mist: ^Mist_Map,
  base: ^renderer.Renderer,
  commands: ^sdl.GPUCommandBuffer,
  source: ^shared.Mist,
) -> bool {
  if source.amount <= 0 {
    return true
  }
  mapped := renderer.stream_map(base, &mist.stream) or_return
  copy(mapped, slice.to_bytes(source.cells[:]))
  gpu.UnmapTransferBuffer(base.device, mist.stream.transfer)
  pass := gpu.BeginCopyPass(commands)
  gpu.UploadToTexture(
    pass,
    {transfer_buffer = mist.stream.transfer},
    {texture = mist.texture, w = u32(shared.MIST_SIZE.x), h = u32(shared.MIST_SIZE.y), d = 1},
    true,
  )
  gpu.EndCopyPass(pass)
  return true
}

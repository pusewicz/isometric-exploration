package passes

import "core:slice"

import "engine:gpu"
import "engine:renderer"
import "vendor:microui"

@(private)
overlay_load :: proc(pass: ^Sprite_Pass, base: ^renderer.Renderer) -> bool {
  if pass.atlas != nil {
    return true
  }
  size := [2]int{microui.DEFAULT_ATLAS_WIDTH, microui.DEFAULT_ATLAS_HEIGHT}
  pixels := make([][4]u8, size.x * size.y, context.temp_allocator)
  for alpha, index in microui.default_atlas_alpha {
    pixels[index] = {255, 255, 255, alpha}
  }
  texture := renderer.texture_create(base, size, {.SAMPLER}) or_return
  bytes := slice.to_bytes(pixels)
  stream, created := renderer.stream_create(base, {.VERTEX}, len(bytes))
  if !created {
    gpu.ReleaseTexture(base.device, texture)
    return false
  }
  defer renderer.stream_destroy(base, &stream)
  mapped, mapped_ok := renderer.stream_map(base, &stream)
  commands := gpu.AcquireCommandBuffer(base.device) if mapped_ok else nil
  if commands == nil {
    gpu.ReleaseTexture(base.device, texture)
    return renderer.report("Cannot upload the letters of the overlay")
  }
  copy(mapped, bytes)
  gpu.UnmapTransferBuffer(base.device, stream.transfer)
  copy_pass := gpu.BeginCopyPass(commands)
  gpu.UploadToTexture(
    copy_pass,
    {transfer_buffer = stream.transfer},
    {texture = texture, w = u32(size.x), h = u32(size.y), d = 1},
    false,
  )
  gpu.EndCopyPass(copy_pass)
  if !gpu.SubmitCommandBuffer(commands) {
    gpu.ReleaseTexture(base.device, texture)
    return renderer.report("Cannot upload the letters of the overlay")
  }
  pass.atlas = texture
  return true
}

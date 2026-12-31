package passes

import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"
import "engine:renderer"
Passes :: struct {
  picture:      ^sdl.GPUTexture,
  picture_size: [2]int,
  stage:        Stage_Pass,
  sprites:      Sprite_Pass,
  overlay:      Sprite_Pass,
}

passes_init :: proc(passes: ^Passes, base: ^renderer.Renderer) -> bool {
  stage_pass_init(&passes.stage, base) or_return
  sprite_pass_init(&passes.overlay, base) or_return
  return sprite_pass_init(&passes.sprites, base)
}

passes_load :: proc(
  passes: ^Passes,
  base: ^renderer.Renderer,
  assets: shared.Picture_Assets,
) -> bool {
  overlay_load(&passes.overlay, base) or_return
  scenes := assets.scenes
  stage_pass_load(&passes.stage, base, &scenes, assets.fire) or_return
  return sprite_pass_load(&passes.sprites, base, assets.atlas)
}

passes_load_scene :: proc(
  passes: ^Passes,
  base: ^renderer.Renderer,
  scene: shared.Scene_Id,
  assets: shared.Scene_Assets,
) -> bool {
  return stage_pass_load_scene(&passes.stage, base, scene, assets)
}

passes_forget :: proc(passes: ^Passes) {
  stage_pass_forget(&passes.stage)
}

passes_load_part :: proc(
  passes: ^Passes,
  base: ^renderer.Renderer,
  scene: shared.Scene_Id,
  part: shared.Model_Part,
  assets: shared.Scene_Assets,
) -> bool {
  return stage_pass_load_part(&passes.stage, base, scene, part, assets)
}

passes_ready :: proc(passes: ^Passes, scene: shared.Scene_Id) -> bool {
  ready := stage_pass_ready(&passes.stage, scene)
  ready &= gpu.PipelineReady(passes.sprites.pipeline)
  ready &= gpu.PipelineReady(passes.overlay.pipeline)
  return ready
}

passes_destroy :: proc(passes: ^Passes, base: ^renderer.Renderer) {
  if base.device == nil {
    return
  }
  stage_pass_destroy(&passes.stage, base)
  sprite_pass_destroy(&passes.overlay, base)
  sprite_pass_destroy(&passes.sprites, base)
  gpu.ReleaseTexture(base.device, passes.picture)
  passes^ = {}
}

passes_draw :: proc(
  passes: ^Passes,
  base: ^renderer.Renderer,
  target: ^renderer.Target,
  picture: ^shared.Picture,
  overlay: []shared.Sprite = nil,
) -> bool {
  resize_picture(passes, base, picture.layout.pixels) or_return
  stage_pass_draw(
    &passes.stage,
    base,
    target.commands,
    passes.picture,
    picture.layout.world,
    &picture.stage,
  ) or_return
  gpu.TimePass(target.commands, "Sprites")
  sprite_pass_draw(
    &passes.sprites,
    base,
    target.commands,
    passes.picture,
    picture.sprites[:],
    shared.picture_size(picture),
  ) or_return
  output := [2]f32{f32(passes.picture_size.x), f32(passes.picture_size.y)}
  gpu.TimePass(target.commands, "Debug windows")
  sprite_pass_draw(
    &passes.overlay,
    base,
    target.commands,
    passes.picture,
    overlay,
    output,
  ) or_return
  fit := shared.fit_whole_steps(passes.picture_size, target.size)
  gpu.TimePass(target.commands, "Window")
  renderer.target_show(
    target,
    passes.picture,
    rectangle(fit.source, fit.source_size),
    rectangle(fit.output, fit.output_size),
    picture.background,
  )
  return true
}

@(private = "file")
rectangle :: proc(position, size: [2]int) -> sdl.Rect {
  return {i32(position.x), i32(position.y), i32(size.x), i32(size.y)}
}

@(private = "file")
resize_picture :: proc(passes: ^Passes, base: ^renderer.Renderer, size: [2]int) -> bool {
  if passes.picture_size == size {
    return true
  }
  created := renderer.texture_create(base, size, {.SAMPLER, .COLOR_TARGET}) or_return
  gpu.ReleaseTexture(base.device, passes.picture)
  passes.picture = created
  passes.picture_size = size
  return true
}

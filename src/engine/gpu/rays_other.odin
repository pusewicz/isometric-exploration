#+build !darwin
package gpu

import sdl "vendor:sdl3"

Ray_Models :: struct {}
Ray_Scene :: struct {}
Ray_Pipeline :: struct {}

rays_supported :: proc() -> bool {
  return false
}

ray_models_create :: proc(info: Ray_Model_Info) -> ^Ray_Models {
  return nil
}

ray_models_destroy :: proc(models: ^Ray_Models) {
}

ray_scene_create :: proc() -> ^Ray_Scene {
  return nil
}

ray_scene_destroy :: proc(scene: ^Ray_Scene) {
}

ray_scene_build :: proc(
  handle: ^sdl.GPUCommandBuffer,
  scene: ^Ray_Scene,
  info: Ray_Build,
) -> bool {
  return false
}

ray_pipeline_create :: proc(code: []u8, names: []Ray_Name) -> ^Ray_Pipeline {
  return nil
}

ray_pipeline_destroy :: proc(pipeline: ^Ray_Pipeline) {
}

ray_dispatch :: proc(
  handle: ^sdl.GPUCommandBuffer,
  pipeline: ^Ray_Pipeline,
  scene: ^Ray_Scene,
  models: ^Ray_Models,
  info: Ray_Dispatch,
) -> bool {
  return false
}

@(private)
rays_timings :: proc(timer: ^Timer) {
}

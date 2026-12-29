package passes

import "../shared"
import "engine:renderer"

@(private = "file")
SHADERS :: "../../build/shaders/"

@(private)
SCREEN_VERTEX :: #load(SHADERS + "screen.vert" + renderer.SHADER_EXTENSION)
@(private)
OCCLUSION_FRAGMENT :: #load(SHADERS + "occlusion.frag" + renderer.SHADER_EXTENSION)
@(private)
LIGHT_FRAGMENT :: #load(SHADERS + "light.frag" + renderer.SHADER_EXTENSION)
@(private)
FINISH_FRAGMENT :: #load(SHADERS + "finish.frag" + renderer.SHADER_EXTENSION)
@(private)
PRESENT_FRAGMENT :: #load(SHADERS + "present.frag" + renderer.SHADER_EXTENSION)

@(private, rodata)
SCENE_VERTEX := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "scene_camp.vert" + renderer.SHADER_EXTENSION),
}

@(private, rodata)
SCENE_FRAGMENT := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "scene_camp.frag" + renderer.SHADER_EXTENSION),
}

@(private, rodata)
SHADOW_FRAGMENT := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "shadow_camp.frag" + renderer.SHADER_EXTENSION),
}

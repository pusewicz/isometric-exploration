package passes

import "../shared"

@(private = "file")
SHADERS :: "../../build/shaders/"

@(private)
SCREEN_VERTEX :: #load(SHADERS + "screen.vert.wgsl")
@(private)
OCCLUSION_FRAGMENT :: #load(SHADERS + "occlusion.frag.wgsl")
@(private)
LIGHT_FRAGMENT :: #load(SHADERS + "light.frag.wgsl")
@(private)
LIGHT_WHOLE_FRAGMENT :: #load(SHADERS + "light_whole.frag.wgsl")
@(private)
LIGHT_SPREAD_FRAGMENT :: #load(SHADERS + "light_spread.frag.wgsl")
@(private)
COVER_FRAGMENT :: #load(SHADERS + "cover.frag.wgsl")
@(private)
HIDDEN_FRAGMENT :: #load(SHADERS + "hidden.frag.wgsl")
@(private)
HAUNT_FRAGMENT :: #load(SHADERS + "haunt.frag.wgsl")
GHOST_FRAGMENT :: #load(SHADERS + "ghost.frag.wgsl")
@(private)
OUTLINE_FRAGMENT :: #load(SHADERS + "outline.frag.wgsl")
@(private)
FINISH_FRAGMENT :: #load(SHADERS + "finish.frag.wgsl")
@(private)
PALETTE_FRAGMENT :: #load(SHADERS + "palette.frag.wgsl")
@(private)
COPY_FRAGMENT :: #load(SHADERS + "copy.frag.wgsl")
@(private)
PRESENT_FRAGMENT :: #load(SHADERS + "present.frag.wgsl")

@(private)
SWEEP_START_COMPUTE :: #load(SHADERS + "sweep_start.comp.wgsl")
@(private)
SWEEP_COMPUTE :: #load(SHADERS + "sweep.comp.wgsl")
@(private)
SWEEP_JOIN_COMPUTE :: #load(SHADERS + "sweep_join.comp.wgsl")
@(private)
SWEEP_BOUNCE_COMPUTE :: #load(SHADERS + "sweep_bounce.comp.wgsl")

@(private)
RAIN_VERTEX :: #load(SHADERS + "rain.vert.wgsl")
@(private)
RAIN_FRAGMENT :: #load(SHADERS + "rain.frag.wgsl")

@(private)
DUST_VERTEX :: #load(SHADERS + "dust.vert.wgsl")
@(private)
DUST_FRAGMENT :: #load(SHADERS + "dust.frag.wgsl")

@(private)
PUFF_VERTEX :: #load(SHADERS + "puff.vert.wgsl")
@(private)
PUFF_FRAGMENT :: #load(SHADERS + "puff.frag.wgsl")

@(private)
FIREFLY_VERTEX :: #load(SHADERS + "firefly.vert.wgsl")
@(private)
FIREFLY_FRAGMENT :: #load(SHADERS + "firefly.frag.wgsl")

@(private)
BLOOD_VERTEX :: #load(SHADERS + "blood.vert.wgsl")
@(private)
BLOOD_FRAGMENT :: #load(SHADERS + "blood.frag.wgsl")

@(private, rodata)
SCENE_VERTEX := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "scene_camp.vert.wgsl"),
}

@(private, rodata)
SCENE_FRAGMENT := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "scene_camp.frag.wgsl"),
}

@(private, rodata)
SHADOW_FRAGMENT := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "shadow_camp.frag.wgsl"),
}

@(private, rodata)
OPENING_FRAGMENT := [shared.Scene_Id][]u8 {
  .Camp = #load(SHADERS + "opening_camp.frag.wgsl"),
}

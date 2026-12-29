package view

import "core:math/linalg"

import "../game"

@(private = "file")
CLOUD_SPEED :: 3.2
@(private = "file")
SKY_COLOR :: [3]f32{0.90, 1.0, 1.12}

@(private)
clouds_prepare :: proc(c: ^Context, rules: ^game.State) -> f32 {
  stage := c.stage
  group := "Weather"
  cover := knob(c, group, "Clouds", rules.sky.clouds, 0, 1)
  stage.clouds = {
    cover = cover,
    light = knob(c, group, "Sun in clouds", 0.16, 0, 1),
    drift = WIND * CLOUD_SPEED * stage.beat,
  }
  soft := cover * knob(c, group, "Sky light", 0.26, 0, 1)
  dark := 1 - rules.sky.rain * knob(c, group, "Rain darkness", 0.3, 0, 1)
  scattered := brightness(stage.sun_color) * SKY_COLOR * soft
  stage.ambient_up = (stage.ambient_up + scattered) * dark
  stage.ambient_down = (stage.ambient_down + scattered * 0.6) * dark
  return cover
}

@(private)
clouds_haze :: proc(c: ^Context, haze: [3]f32) -> [3]f32 {
  gray := brightness(haze) * SKY_COLOR * 0.75
  return linalg.lerp(haze, gray, c.stage.clouds.cover * 0.8)
}

@(private = "file")
brightness :: proc(color: [3]f32) -> f32 {
  return linalg.dot(color, [3]f32{0.299, 0.587, 0.114})
}

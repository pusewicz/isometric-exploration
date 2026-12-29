package view

import "core:math"

import "../game"

@(private = "file")
DRIP_WETNESS :: [2]f32{0.1, 0.8}
@(private = "file")
SLANT :: [2]f32{0.12, 0.75}

@(private)
rain_prepare :: proc(c: ^Context, rules: ^game.State) {
  group := "Weather"
  sky := &rules.sky
  c.stage.rain = {
    amount = knob(c, group, "Rain", sky.rain, 0, 1),
    drips  = math.smoothstep(DRIP_WETNESS[0], DRIP_WETNESS[1], sky.wetness),
    slant  = WIND * math.lerp(SLANT[0], SLANT[1], sky.wind),
  }
}

package view

import "core:math"

import "../game"
import "../shared"

@(private = "file")
FLASH_TICKS :: shared.TICKS_PER_SECOND / 15
@(private = "file")
FLASH_COLOR :: [3]f32{1.75, 1.95, 2.35}
@(private = "file")
FLASH_SKY :: 0.16
@(private = "file")
FLASH_HEIGHT :: 1.1
@(private = "file")
FAR_POWER :: 0.4
@(private = "file")
SHADOW_DEPTH :: 0.7
@(private = "file")
THUNDER_FIRST :: 0.3
@(private = "file")
THUNDER_LAST :: 5

@(private = "file", rodata)
FLASH_POWER := [?]f32{1, 0.6, 0.25, 0.1, 0.04, 0.7, 0.45, 0.25, 0.14, 0.07, 0.03}

#assert(THUNDER_LAST < game.STRIKE_LEAST_SECONDS)

@(private)
lightning_prepare :: proc(c: ^Context, rules: ^game.State) -> (shadow: f32) {
  sky := &rules.sky
  size := knob(c, "Weather", "Lightning", 1, 0, 2)
  if sky.strikes == 0 {
    return 0
  }
  shown := int(rules.tick - sky.strike.tick) / FLASH_TICKS
  if shown >= len(FLASH_POWER) {
    return 0
  }
  strike := &sky.strike
  power := FLASH_POWER[shown] * math.lerp(f32(1), FAR_POWER, strike.away) * size
  stage := c.stage
  turn := strike.side * math.PI / 2
  stage.sun = {math.sin(turn), FLASH_HEIGHT, -math.cos(turn)}
  stage.sun_color = stage.sun_color * stage.clouds.light + FLASH_COLOR * power
  stage.clouds.light = 1
  stage.ambient_up += FLASH_COLOR * FLASH_SKY * power
  stage.ambient_down += FLASH_COLOR * FLASH_SKY * 0.5 * power
  return SHADOW_DEPTH * min(power, 1)
}

@(private)
thunders :: proc(rules: ^game.State) -> int {
  sky := &rules.sky
  if sky.strikes == 0 {
    return 0
  }
  delay := math.lerp(f32(THUNDER_FIRST), THUNDER_LAST, sky.strike.away)
  heard := rules.tick - sky.strike.tick >= u64(delay * shared.TICKS_PER_SECOND)
  return sky.strikes if heard else sky.strikes - 1
}

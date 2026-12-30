package view

import "core:math"

import "../game"
import "../shared"

FIRE :: #load("../../assets/fire.png")

@(private = "file")
SHOWN_PER_SECOND :: 15
@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / SHOWN_PER_SECOND
@(private = "file")
SIZE :: [2]f32{1.5, 1.75}
@(private = "file")
FLARE_SIZE :: [2]f32{1.15, 1.35}
@(private = "file")
FLARE_RISE_SECONDS :: 0.3
@(private = "file")
FLARE_FALL_SECONDS :: 0.6
@(private = "file")
RAIN_LOSS :: 0.3
@(private = "file")
SIDE_LEAN :: -0.05
@(private = "file")
STORM_LEAN :: -0.35
@(private = "file")
GUST_LEAN :: -0.16

#assert(shared.TICKS_PER_SECOND % SHOWN_PER_SECOND == 0)

Fire :: struct {
  frame: int,
  size:  [2]f32,
  lean:  f32,
  glow:  f32,
}

@(private)
fire_at :: proc(rules: ^game.State) -> Fire {
  shown := rules.tick / SHOWN_TICKS
  frame := int(shown % shared.FIRE_FRAMES)
  flare := flare_strength(rules, shown * SHOWN_TICKS)
  scale := [2]f32{math.lerp(f32(1), FLARE_SIZE.x, flare), math.lerp(f32(1), FLARE_SIZE.y, flare)}
  gust := gust_at_tick(rules, shown * SHOWN_TICKS, game.hex_place(game.LEVEL_SPOTS[.Brazier].at))
  scale.y *= 1 - RAIN_LOSS * rules.sky.rain
  return {
    frame = frame,
    size = SIZE * scale,
    lean = math.lerp(f32(SIDE_LEAN), STORM_LEAN, rules.sky.wind) + GUST_LEAN * gust,
    glow = shared.FIRE_GLOW[frame] * scale.x * scale.y,
  }
}

@(private = "file")
flare_strength :: proc(rules: ^game.State, tick: u64) -> f32 {
  if !game.is_flaring(rules) {
    return 0
  }
  left := f32(rules.flare_until - tick) * shared.TICK_SECONDS
  past := game.FLARE_TICKS * shared.TICK_SECONDS - left
  return clamp(min(past / FLARE_RISE_SECONDS, left / FLARE_FALL_SECONDS), 0, 1)
}

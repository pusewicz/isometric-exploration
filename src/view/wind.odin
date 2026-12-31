package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private)
WIND :: [2]f32{-0.42, 0.16}
@(private = "file")
GUST_SPEED :: 4.0
@(private = "file")
GUST_EDGES :: [2]f32{-0.15, 0.75}
@(private = "file")
DUST_CALM :: 0.65
@(private = "file")
DUST_WIND :: 0.35
@(private = "file")
DUST_WETNESS :: 0.35

@(private = "file")
Gust_Shape :: struct {
  length: f32,
  turn:   f32,
  offset: f32,
  power:  f32,
}

@(private = "file", rodata)
GUST_SHAPES := [shared.GUST_WAVES]Gust_Shape {
  {31, 0.15, 0.0, 0.40},
  {19, -0.35, 1.7, 0.28},
  {11.3, 0.50, 4.1, 0.20},
  {6.7, -0.70, 2.6, 0.12},
}

@(private)
wind_at :: proc(time, strong: f32) -> (wind: shared.Wind) {
  way := linalg.normalize(WIND)
  wind.way = way
  wind.strength = 1 + strong
  wind.edges = GUST_EDGES
  for shape, index in GUST_SHAPES {
    sine, cosine := math.sincos(shape.turn)
    turned := [2]f32{way.x * cosine - way.y * sine, way.x * sine + way.y * cosine}
    dense := math.TAU / shape.length
    wind.waves[index] = {
      along = turned * dense,
      phase = math.mod(shape.offset - gust_travel(time) * dense, math.TAU),
      power = shape.power,
    }
  }
  return wind
}

@(private)
gust_travel :: proc(seconds: f32) -> f32 {
  return seconds * GUST_SPEED
}

@(private)
gust_at :: proc(wind: ^shared.Wind, place: [2]f32) -> f32 {
  sum: f32
  for wave in wind.waves {
    sum += wave.power * math.sin(linalg.dot(wave.along, place) + wave.phase)
  }
  return math.smoothstep(wind.edges[0], wind.edges[1], sum)
}

@(private)
gust_at_tick :: proc(rules: ^game.State, tick: u64, place: [2]f32) -> f32 {
  time := f32(tick % TIME_WRAP) * shared.TICK_SECONDS
  wind := wind_at(time, rules.sky.wind)
  return gust_at(&wind, place)
}

@(private)
dust_dry :: proc(sky: ^game.Sky) -> f32 {
  return 1 - math.smoothstep(f32(0), DUST_WETNESS, max(sky.wetness, sky.rain))
}

@(private)
dust_prepare :: proc(c: ^Context, rules: ^game.State) {
  sky := &rules.sky
  strong := math.lerp(f32(DUST_CALM), 1, min(sky.wind / DUST_WIND, 1))
  c.stage.dust = knob(c, "Weather", "Blown dust", strong * dust_dry(sky), 0, 2)
}

package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
TUFTS_PER_FIREFLY :: 10
@(private = "file")
POND_FIREFLIES :: 2
@(private = "file")
POND_REACH :: [2]f32{0.3, 1.25}
@(private = "file")
PLACE_SALT :: 3100
@(private = "file")
HOME_REACH :: 0.3
@(private = "file")
WANDER_REACH :: 0.45
@(private = "file")
HEIGHTS :: [2]f32{0.45, 1.5}
@(private = "file")
SWING_HEIGHT :: 0.14
@(private = "file")
FLASH_RISE :: 0.3
@(private = "file")
WANDER_SECONDS :: [2]f32{8, 17}
@(private = "file")
FLASH_SECONDS :: [2]f32{4.5, 8}
@(private = "file")
FLASH_DARKEST :: 0.01
@(private = "file")
RAIN_LIMIT :: 0.15
@(private = "file")
WIND_LOSS :: 0.75
@(private = "file")
GOLDEN_PART :: 0.618034
@(private = "file")
COLOR_GREEN :: [3]f32{0.52, 1.0, 0.16}
@(private = "file")
COLOR_YELLOW :: [3]f32{0.86, 0.95, 0.16}

@(private = "file")
Swarm :: struct {
  mesh:   int,
  amount: f32,
  power:  f32,
  count:  int,
}

@(private)
fireflies_amount :: proc(day: ^Daylight, sky: ^game.Sky) -> f32 {
  dry := 1 - math.smoothstep(f32(0), RAIN_LIMIT, sky.rain)
  return day.fireflies * dry * (1 - WIND_LOSS * sky.wind)
}

@(private)
fireflies_draw :: proc(c: ^Context, rules: ^game.State) {
  swarm := Swarm {
    amount = knob(c, "Fireflies", "Amount", 1, 0, 1) * fireflies_amount(&c.day, &rules.sky),
    power  = knob(c, "Fireflies", "Glow", 1, 0, 3),
  }
  if swarm.amount <= 0 {
    return
  }
  swarm.mesh = mesh_index(c, "flame")
  tuft := mesh_index(c, "grass_tuft")
  tufts := 0
  for &node in c.pack.nodes {
    if int(node.mesh) != tuft {
      continue
    }
    tufts += 1
    if tufts % TUFTS_PER_FIREFLY == 0 {
      rows := shared.pack_rows(&node)
      firefly_draw(c, &swarm, {rows[0].w, rows[2].w})
    }
  }
  if !c.stage.water.on {
    return
  }
  low, high := c.stage.water.low.xz, c.stage.water.high.xz
  for index in 0 ..< POND_FIREFLIES {
    angle := f32(index) / POND_FIREFLIES * math.TAU
    away := math.lerp(POND_REACH[0], POND_REACH[1], random(index, PLACE_SALT))
    side := [2]f32{math.cos(angle), math.sin(angle)} * away
    firefly_draw(c, &swarm, (low + high) / 2 + side * (high - low) / 2)
  }
}

@(private = "file")
firefly_draw :: proc(c: ^Context, swarm: ^Swarm, near: [2]f32) {
  index := swarm.count
  swarm.count += 1
  part :: proc(index, number: int) -> f32 {
    return random(index, PLACE_SALT + 1 + number)
  }
  home := near + ([2]f32{part(index, 0), part(index, 1)} * 2 - 1) * HOME_REACH
  order := math.mod(f32(index) * GOLDEN_PART, 1)
  present := clamp((swarm.amount - order * 0.8) / 0.2, 0, 1)
  if present <= 0 || !firefly_has_room(home) {
    return
  }
  age := cycle_part(c.tick, FLASH_SECONDS, part(index, 3), part(index, 4))
  flash := math.smoothstep(f32(0), 0.10, age) * (1 - math.smoothstep(f32(0.22), 0.62, age))
  flash *= present
  if flash < FLASH_DARKEST {
    return
  }
  swing :: proc(tick, index, number: int) -> f32 {
    return math.sin(
      math.TAU * cycle_part(tick, WANDER_SECONDS, part(index, number), part(index, number + 1)),
    )
  }
  wide := [2]f32{swing(c.tick, index, 5), swing(c.tick, index, 7)} * 0.7
  wide += [2]f32{swing(c.tick, index, 9), swing(c.tick, index, 11)} * 0.3
  place := home + wide * WANDER_REACH
  height := math.lerp(HEIGHTS[0], HEIGHTS[1], part(index, 13) * part(index, 13))
  height += swing(c.tick, index, 14) * SWING_HEIGHT + age * FLASH_RISE
  draw(
    c,
    swarm.mesh,
    {
      at = {place.x, height, place.y},
      tint = linalg.lerp(COLOR_GREEN, COLOR_YELLOW, part(index, 16)),
      custom = flash * swarm.power,
      flags = {.Glowing},
    },
  )
}

@(private = "file")
firefly_has_room :: proc(home: [2]f32) -> bool {
  hex := game.hex_from_place(home)
  if game.level_is_tall(hex) || game.level_is_indoor(hex) {
    return false
  }
  for direction in game.Direction {
    next := game.hex_next(hex, direction)
    if game.level_is_tall(next) || game.level_is_indoor(next) {
      return false
    }
  }
  return true
}

@(private = "file")
cycle_part :: proc(tick: int, seconds: [2]f32, speed, start: f32) -> f32 {
  length := math.lerp(seconds[0], seconds[1], speed)
  cycles := int(TIME_WRAP / shared.TICKS_PER_SECOND / length)
  passed := f32(tick * cycles % TIME_WRAP) / TIME_WRAP
  return math.mod(passed + start, 1)
}

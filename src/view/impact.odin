package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

IMPACT_REACH :: 3.0
@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / 15
@(private = "file")
SHOWN_SECONDS :: f32(1) / 15
@(private = "file")
DUST_SECONDS :: 1.8
@(private = "file")
DUST_PUFFS :: 9
@(private = "file")
WET_DUST_LOSS :: 0.6
@(private = "file")
WET_POWER_LOSS :: 0.45
@(private = "file")
WET_DARKNESS :: 0.35
@(private = "file")
CHIPS :: 9
@(private = "file")
CHIP_SECONDS :: 1.2
@(private = "file")
CHIP_FALL :: 9.0
@(private = "file")
SHOWN_LIMIT :: int(max(DUST_SECONDS, CHIP_SECONDS) * 15)
@(private = "file")
LINE_STEP :: 0.25
@(private = "file")
SPREAD :: 0.9
@(private = "file")
IMPACT_SALT :: 400
@(private = "file")
CHEST :: 1.25
@(private = "file")
WALL_HEIGHT :: 1.2
@(private = "file")
LOW_HEIGHT :: 0.7
@(private = "file")
GROUND_HEIGHT :: 0.05
@(private = "file")
DUST_TINT :: [3]f32{0.96, 0.92, 0.86}
@(private = "file")
LEATHER :: [3]f32{0.86, 0.68, 0.48}

Impact_Kind :: enum {
  Person,
  Ground,
  Low,
  Wall,
}

Impact :: struct {
  kind:  Impact_Kind,
  at:    [3]f32,
  ahead: [2]f32,
}

impact_of :: proc(shot: ^game.Shot, count: int) -> Impact {
  from, target := game.hex_place(shot.from), game.hex_place(shot.target)
  ahead := linalg.normalize0(target - from)
  if shot.hit {
    return {.Person, {target.x, CHEST, target.y}, ahead}
  }
  aside := (random(count, IMPACT_SALT) - 0.5) * 2 * SPREAD
  beyond := 1 + (IMPACT_REACH - 1) * random(count, IMPACT_SALT + 1)
  goal := target + ahead * beyond + [2]f32{-ahead.y, ahead.x} * aside
  line := goal - from
  steps := int(math.ceil(linalg.length(line) / LINE_STEP))
  last := from
  for step in 1 ..= steps {
    place := from + line * (f32(step) / f32(steps))
    hex := game.hex_from_place(place)
    if game.level_is_tall(hex) {
      return {.Wall, {last.x, WALL_HEIGHT, last.y}, ahead}
    }
    near := game.hex_distance(shot.from, hex) >= game.hex_distance(shot.from, shot.target) - 1
    if near && hex != shot.from && game.level_is_low(hex) {
      return {.Low, {last.x, LOW_HEIGHT, last.y}, ahead}
    }
    last = place
  }
  return {.Ground, {last.x, GROUND_HEIGHT, last.y}, ahead}
}

@(private)
impact_draw :: proc(c: ^Context, rules: ^game.State) {
  fight := &rules.fight
  if fight.shots == 0 {
    return
  }
  shown := int(rules.tick - fight.shot.tick) / SHOWN_TICKS
  if shown >= SHOWN_LIMIT {
    return
  }
  impact := impact_of(&fight.shot, fight.shots)
  time := f32(shown) * SHOWN_SECONDS
  drift := puff_drift(rules, fight.shot.tick, impact.at.xz)
  dust_draw(c, &impact, fight.shots, time, drift, rules.sky.wetness)
  chips_draw(c, &impact, fight.shots, time)
}

@(private = "file")
dust_draw :: proc(
  c: ^Context,
  impact: ^Impact,
  shot: int,
  time: f32,
  drift: [2]f32,
  wetness: f32,
) {
  puffs := DUST_PUFFS / 3
  power := f32(0.5)
  if impact.kind != .Person {
    puffs = int(math.ceil(DUST_PUFFS * (1 - WET_DUST_LOSS * wetness)))
    power = 1 - WET_POWER_LOSS * wetness
  }
  for index in 0 ..< puffs {
    values: [5]f32
    for &value, salt in values {
      value = random(index + shot * DUST_PUFFS, IMPACT_SALT + 10 + salt)
    }
    age := time / (DUST_SECONDS * (0.55 + 0.45 * values[0]))
    if age >= PUFF_OLDEST {
      continue
    }
    angle := math.TAU * values[1]
    way := (1 - math.exp(-4 * time)) * (0.2 + 0.7 * values[2]) * power
    side := [2]f32{math.cos(angle), math.sin(angle)} * way
    if impact.kind == .Ground {
      side += impact.ahead * way * 0.8
    } else {
      side -= impact.ahead * way * 0.8
    }
    side += drift * time
    size := (0.25 + 0.25 * values[3] + 0.6 * (1 - math.exp(-2 * time))) * power
    lift := (1 - math.exp(-3 * time)) * (0.3 + 0.8 * values[4]) * power
    at := impact.at + [3]f32{side.x, lift, side.y}
    at.y = max(at.y, size / 2)
    puff_draw(c, at, size, SMOKE_KIND + age, values[0], DUST_TINT * (1 - WET_DARKNESS * wetness))
  }
}

@(private = "file")
chips_draw :: proc(c: ^Context, impact: ^Impact, shot: int, time: f32) {
  if time >= CHIP_SECONDS {
    return
  }
  is_person := impact.kind == .Person
  mesh := mesh_index(c, "scrap_plank" if is_person else "rock_0")
  tint := LEATHER if is_person else [3]f32{1, 1, 1}
  size, wide := f32(1), f32(2.6)
  if is_person {
    size, wide = 1.7, 4.4
  }
  way := impact.ahead if is_person || impact.kind == .Ground else -impact.ahead
  for index in 0 ..< CHIPS {
    values: [5]f32
    for &value, salt in values {
      value = random(index + shot * CHIPS, IMPACT_SALT + 20 + salt)
    }
    across := [2]f32{-way.y, way.x} * (values[0] - 0.5) * wide
    speed := way * (0.4 + 1.6 * values[1]) + across
    rise := 1.6 + 2.4 * values[2]
    landing := (rise + math.sqrt(rise * rise + 2 * CHIP_FALL * impact.at.y)) / CHIP_FALL
    flown := min(time, landing)
    place := impact.at.xz + speed * flown
    height := impact.at.y + rise * flown - CHIP_FALL * flown * flown / 2
    if !game.level_is_open(game.hex_from_place(place)) {
      continue
    }
    draw(
      c,
      mesh,
      {
        at = {place.x, max(height, 0.03), place.y},
        turn = {flown * 11 * values[3], math.TAU * values[4], flown * 9 * values[0]},
        scale = (0.12 + 0.12 * values[3]) * size,
        tint = tint,
        id = DEBRIS_ID,
      },
    )
  }
}

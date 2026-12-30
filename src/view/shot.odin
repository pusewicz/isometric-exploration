package view

import "core:math"

import "../game"
import "../shared"

@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / 15
@(private = "file")
SHOWN_SECONDS :: f32(1) / 15
@(private = "file")
SMOKE_SECONDS :: 2.6
@(private = "file")
SMOKE_SHOWN :: int(SMOKE_SECONDS * 15)
@(private = "file")
SMOKE_PUFFS :: 11
@(private = "file")
PUFF_WIND :: 0.6
@(private = "file")
PUFF_GUST :: [2]f32{0.7, 1.9}
@(private = "file")
STORM_WIND :: 1.5
@(private = "file")
FLASH_RADIUS :: 9
@(private = "file")
FLASH_COLOR :: [3]f32{7.5, 4.2, 1.7}
@(private = "file")
FLASH_KIND :: 1
SMOKE_KIND :: 2
PUFF_OLDEST :: 0.99
@(private = "file")
MUZZLE_AHEAD :: 0.85
@(private = "file")
MUZZLE_HEIGHT :: 1.62

@(private = "file", rodata)
FLASH_POWER := [?]f32{1, 0.5, 0.16}
@(private = "file", rodata)
FLASH_AHEAD := [?]f32{0.10, 0.42, 0.70}
@(private = "file", rodata)
FLASH_SIZE := [?]f32{0.85, 0.62, 0.40}

@(private)
shot_draw :: proc(c: ^Context, rules: ^game.State) {
  fight := &rules.fight
  if fight.shots == 0 {
    return
  }
  shown := int(rules.tick - fight.shot.tick) / SHOWN_TICKS
  if shown >= SMOKE_SHOWN {
    return
  }
  step := game.direction_step(game.direction_towards(fight.shot.from, fight.shot.target))
  place := game.hex_place(fight.shot.from) + step * MUZZLE_AHEAD
  muzzle := [3]f32{place.x, MUZZLE_HEIGHT, place.y}
  ahead := [3]f32{step.x, 0, step.y}
  if shown < len(FLASH_POWER) {
    power := FLASH_POWER[shown]
    light(c, muzzle + ahead * 0.3, FLASH_RADIUS, FLASH_COLOR * power, shadow = true)
    if shown < len(FLASH_POWER) - 1 {
      for size, index in FLASH_SIZE {
        puff_draw(
          c,
          muzzle + ahead * FLASH_AHEAD[index],
          size * (0.6 + 0.4 * power),
          FLASH_KIND + f32(shown) / len(FLASH_POWER),
          random(index, fight.shots * 7 + shown),
        )
      }
    }
  }
  time := f32(shown) * SHOWN_SECONDS
  drift := puff_drift(rules, fight.shot.tick, muzzle.xz)
  for index in 0 ..< SMOKE_PUFFS {
    values: [5]f32
    for &value, salt in values {
      value = random(index + fight.shots * SMOKE_PUFFS, salt + 1)
    }
    age := time / (SMOKE_SECONDS * (0.55 + 0.45 * values[0]))
    if age >= PUFF_OLDEST {
      continue
    }
    way := (1 - math.exp(-3.2 * time)) * (0.15 + 1.35 * values[1])
    side := (values[2] - 0.5) * way * 0.7
    at := muzzle + ahead * way + [3]f32{-ahead.z, 0, ahead.x} * side
    at.y += (values[3] - 0.5) * 0.25 + 0.28 * time
    at.x += drift.x * time
    at.z += drift.y * time
    size := 0.28 + 0.30 * values[4] + 0.75 * (1 - math.exp(-1.6 * time))
    puff_draw(c, at, size, SMOKE_KIND + age, values[0])
  }
}

@(private)
puff_drift :: proc(rules: ^game.State, tick: u64, place: [2]f32) -> [2]f32 {
  gust := math.lerp(PUFF_GUST[0], PUFF_GUST[1], gust_at_tick(rules, tick, place))
  return WIND * PUFF_WIND * gust * (1 + STORM_WIND * rules.sky.wind)
}

@(private)
puff_draw :: proc(c: ^Context, center: [3]f32, size, custom, phase: f32, tint := [3]f32{1, 1, 1}) {
  flags := shared.Instance_Flags{.Billboard, .No_Shadow}
  if custom >= SMOKE_KIND {
    flags += {.Blended}
  }
  mesh := mesh_index(c, "flame")
  card := &c.pack.meshes[mesh]
  wide := f32(card.high.x) - f32(card.low.x)
  high := f32(card.high.y) - f32(card.low.y)
  draw(
    c,
    mesh,
    {
      at = center - {0, size / 2, 0},
      scale = {size / wide, size / high, 1},
      id = PUFF_ID,
      tint = tint,
      phase = phase,
      custom = custom,
      flags = flags,
    },
  )
}

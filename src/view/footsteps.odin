package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
MAX_FOOTSTEPS :: 24
@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / 15
@(private = "file")
SECONDS :: 1.1
@(private = "file")
LIFE_TICKS :: int(SECONDS * shared.TICKS_PER_SECOND)
@(private = "file")
PUFFS :: 2
@(private = "file")
SALT :: 1409
@(private = "file")
FIRST_AGE :: 0.45
@(private = "file")
FOOT_SIDE :: 0.12

Footstep :: struct {
  tick:  u64,
  place: [2]f32,
  way:   [2]f32,
}

Footsteps :: struct {
  count: int,
  steps: [MAX_FOOTSTEPS]Footstep,
}

@(private)
foot_landed :: proc(
  state: ^State,
  actor: ^game.Actor,
  id: game.Actor_Id,
) -> (
  half: int,
  ok: bool,
) {
  half = stride_half(actor)
  return half, id != .Cat && id != .Cart && half >= 0 && half != state.strides[int(id)]
}

@(private)
footsteps_update :: proc(state: ^State, rules: ^game.State) {
  dusty := dust_dry(&rules.sky) > 0
  for index in 0 ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    actor := game.actor_at(rules, id)
    half := foot_landed(state, actor, id) or_continue
    place := game.actor_place(actor)
    if !dusty || game.level_is_indoor(game.hex_from_place(place)) {
      continue
    }
    if game.is_guest(id) &&
       (!game.is_near_camera(rules, actor.hex) || is_full(state, rules.tick)) {
      continue
    }
    way := linalg.normalize(game.direction_step(actor.facing))
    side := [2]f32{-way.y, way.x} * (FOOT_SIDE if half == 0 else -FOOT_SIDE)
    footsteps := &state.footsteps
    footsteps.steps[footsteps.count % MAX_FOOTSTEPS] = {rules.tick, place + side, way}
    footsteps.count += 1
  }
}

@(private = "file")
is_full :: proc(state: ^State, tick: u64) -> bool {
  footsteps := &state.footsteps
  oldest := &footsteps.steps[footsteps.count % MAX_FOOTSTEPS]
  return footsteps.count >= MAX_FOOTSTEPS && tick - oldest.tick < u64(LIFE_TICKS)
}

@(private)
footsteps_draw :: proc(c: ^Context, footsteps: ^Footsteps, rules: ^game.State) {
  power := math.sqrt(dust_dry(&rules.sky))
  if power <= 0 {
    return
  }
  first := max(footsteps.count - MAX_FOOTSTEPS, 0)
  for number in first ..< footsteps.count {
    step := &footsteps.steps[number % MAX_FOOTSTEPS]
    if step.tick > rules.tick || rules.tick - step.tick >= u64(LIFE_TICKS) {
      continue
    }
    passed := int(rules.tick - step.tick) / SHOWN_TICKS * SHOWN_TICKS
    time := f32(passed) * shared.TICK_SECONDS
    drift := puff_drift(rules, step.tick, step.place)
    for index in 0 ..< PUFFS {
      values: [4]f32
      for &value, salt in values {
        value = random(index + number * PUFFS, SALT + salt)
      }
      age := math.lerp(f32(FIRST_AGE), 1, time / (SECONDS * (0.6 + 0.4 * values[0])))
      if age >= PUFF_OLDEST {
        continue
      }
      spread := 1 - math.exp(-4 * time)
      aside := [2]f32{-step.way.y, step.way.x} * (values[1] - 0.5) * 0.5
      place := step.place + (aside - step.way * (0.1 + 0.2 * values[2])) * spread + drift * time
      size := (0.14 + 0.08 * values[3] + 0.26 * spread) * power
      at := [3]f32{place.x, size / 2 + 0.10 * spread, place.y}
      puff_draw(c, at, size, SMOKE_KIND + age, values[0], DUST_TINT)
    }
  }
}

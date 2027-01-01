package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
SALT :: 6121
@(private = "file")
ROCK_RADIUS :: 0.31
@(private = "file")
FALL :: 9.8
@(private = "file")
TRACER_TICKS :: 5
@(private = "file")
TRACERS :: 7
@(private = "file")
TRACER_TINT :: [3]f32{1.0, 0.86, 0.52}
@(private = "file")
TRACER_WIDE :: 0.02
@(private = "file")
MUZZLE :: [2]f32{0.95, 1.62}
@(private = "file")
SPARK_TINTS :: [2][3]f32{{1.0, 0.78, 0.36}, {0.92, 0.34, 0.06}}
@(private = "file")
SPARK_WIDE :: 0.034
@(private = "file")
SPARK_STREAK :: 0.06
@(private = "file")
SPARK_SECONDS :: 0.7
@(private = "file")
IMPACT_SPARKS :: 30
@(private = "file")
HAMMER_SPARKS :: 30
@(private = "file")
HAMMER_LIGHT :: [3]f32{4.2, 2.2, 0.8}
@(private = "file")
HAMMER_AGAIN :: 0.17
@(private = "file")
HAMMER_HEIGHT :: 1.0
@(private = "file")
EMBERS :: 44
@(private = "file")
EMBER_SECONDS :: 1.7
@(private = "file")
EMBER_HEIGHT :: 0.8
@(private = "file")
DROPS :: 44
@(private = "file")
DROP_SECONDS :: 1.1
@(private = "file")
SPOUT :: [3]f32{-0.845, 0.84, 0.33}
@(private = "file")
PAD :: 0.1
@(private = "file")
DROP_TINT :: [3]f32{0.66, 0.84, 0.90}
@(private = "file")
CASING_HEIGHT :: 1.1
@(private = "file")
CASING_RISE :: 1.9
@(private = "file")
CASING_BOUNCE :: 0.38
@(private = "file")
CASING_SIZE :: [2]f32{0.045, 0.12}
@(private = "file")
CASING_TINT :: [3]f32{0.56, 0.07, 0.05}
@(private = "file")
BRASS_TINT :: [3]f32{0.80, 0.58, 0.24}
@(private = "file")
THROW_HURT :: 0.34
@(private = "file")
THROW_DEADLY :: 1.15
@(private = "file")
THROW_UNITS :: 6.0
@(private = "file")
RECOIL :: 0.16
@(private = "file")
RECOIL_UNITS :: 9

person_place :: proc(rules: ^game.State, id: game.Actor_Id, ahead: f32 = 0) -> [2]f32 {
  actor := game.actor_at(rules, id)
  place := game.actor_place(actor)
  if id not_in game.FIGHTERS || rules.fight.shots == 0 {
    return place
  }
  shot := &rules.fight.shot
  units := f32(actor.units) + ahead
  #partial switch actor.activity {
  case .Shoot:
    if units >= game.SHOOT_ACTION && shot.shooter == id {
      part := clamp(1 - (units - game.SHOOT_ACTION) / RECOIL_UNITS, 0, 1)
      return place - shot_way(shot) * RECOIL * part
    }
  case .Hurt:
    if shot.shooter != id {
      back := 1 - units / game.HURT_UNITS
      return thrown(place, shot_way(shot), THROW_HURT * back * back)
    }
  case .Fall, .Down:
    if shot.shooter != id {
      flown := units if actor.activity == .Fall else game.FALL_UNITS
      return thrown(place, shot_way(shot), THROW_DEADLY * (1 - math.exp(-flown / THROW_UNITS)))
    }
  }
  return place
}

@(private = "file")
thrown :: proc(place, way: [2]f32, length: f32) -> [2]f32 {
  STEPS :: 6
  reached := place
  for step in 1 ..= STEPS {
    next := place + way * (length * f32(step) / STEPS)
    if !game.level_is_open(game.hex_from_place(next)) {
      break
    }
    reached = next
  }
  return reached
}

@(private)
effects_draw :: proc(c: ^Context, feel: ^Feel, rules: ^game.State) {
  tracers_draw(c, rules)
  casings_draw(c, feel, rules)
  if time, ok := used_since(c, feel, rules, .Bench); ok {
    place := spot_place(.Bench, HAMMER_HEIGHT)
    sparks_draw(c, place, {0, 2.2, 0}, 2.6, HAMMER_SPARKS, time, rules.uses[.Bench])
    glows := math.exp(-14 * time)
    if time >= HAMMER_AGAIN {
      glows += 0.6 * math.exp(-14 * (time - HAMMER_AGAIN))
    }
    if glows > 0.02 {
      light(c, place + {0, 0.4, 0}, 5, HAMMER_LIGHT * glows)
    }
    sparks_draw(
      c,
      place,
      {0, 1.1, 0},
      1.5,
      HAMMER_SPARKS / 2,
      time - HAMMER_AGAIN,
      rules.uses[.Bench] + 50,
    )
  }
  if time, ok := used_since(c, feel, rules, .Brazier); ok {
    embers_draw(c, rules, time)
  }
  if time, ok := used_since(c, feel, rules, .Pump); ok {
    drops_draw(c, time, rules.uses[.Pump])
  }
}

@(private = "file")
used_since :: proc(
  c: ^Context,
  feel: ^Feel,
  rules: ^game.State,
  spot: game.Spot_Kind,
) -> (
  time: f32,
  ok: bool,
) {
  tick := feel.used[spot].? or_return
  if tick > rules.tick || rules.tick - tick > 2 * shared.TICKS_PER_SECOND {
    return 0, false
  }
  return seconds_since(c, rules, tick), true
}

@(private = "file")
seconds_since :: proc(c: ^Context, rules: ^game.State, tick: u64) -> f32 {
  return (f32(rules.tick - tick) + c.part) * shared.TICK_SECONDS
}

@(private = "file")
spot_place :: proc(spot: game.Spot_Kind, height: f32) -> [3]f32 {
  place := game.hex_place(game.LEVEL_SPOTS[spot].at)
  return {place.x, height, place.y}
}

@(private = "file")
tracers_draw :: proc(c: ^Context, rules: ^game.State) {
  fight := &rules.fight
  if fight.shots == 0 || rules.tick - fight.shot.tick >= TRACER_TICKS {
    return
  }
  part := (f32(rules.tick - fight.shot.tick) + c.part) / TRACER_TICKS
  impact := impact_of(&fight.shot, fight.shots)
  step := linalg.normalize(
    game.direction_step(game.direction_towards(fight.shot.from, fight.shot.target)),
  )
  place := game.hex_place(fight.shot.from) + step * MUZZLE.x
  muzzle := [3]f32{place.x, MUZZLE.y, place.y}
  for index in 0 ..< TRACERS {
    spread: [3]f32
    for &value, axis in spread {
      value = (random(index + fight.shots * TRACERS, SALT + axis) - 0.5) * 0.7
    }
    end := impact.at + spread
    end.y = max(end.y, 0.04)
    first := 0.15 + 0.25 * random(index + fight.shots * TRACERS, SALT + 3)
    start := math.lerp(muzzle, end, min(first + (1 - first) * part, 1))
    streak_draw(c, start, end, TRACER_WIDE * (1 - 0.6 * part), TRACER_TINT, 1)
  }
}

@(private)
impact_sparks :: proc(c: ^Context, rules: ^game.State, impact: ^Impact) {
  fight := &rules.fight
  count := IMPACT_SPARKS / 3 if impact.kind == .Ground else IMPACT_SPARKS
  back := -impact.ahead * 1.4
  if impact.kind == .Ground {
    back = impact.ahead * 1.2
  }
  time := seconds_since(c, rules, fight.shot.tick)
  sparks_draw(c, impact.at, {back.x, 1.5, back.y}, 2.6, count, time, fight.shots)
}

@(private = "file")
sparks_draw :: proc(c: ^Context, at, way: [3]f32, spread: f32, count: int, time: f32, seed: int) {
  if time < 0 || time >= SPARK_SECONDS {
    return
  }
  for index in 0 ..< count {
    values: [5]f32
    for &value, salt in values {
      value = random(index + seed * IMPACT_SPARKS, SALT + 10 + salt)
    }
    life := SPARK_SECONDS * (0.35 + 0.65 * values[0])
    if time >= life {
      continue
    }
    velocity := way + ([3]f32{values[1], values[2], values[3]} - 0.5) * 2 * spread
    place := at + velocity * time
    place.y -= FALL * time * time / 2
    velocity.y -= FALL * time
    if place.y < 0.03 {
      place.y = 0.06 - place.y * 0.4
      velocity.y *= -0.4
    }
    cold := time / life
    tint := math.lerp(SPARK_TINTS[0], SPARK_TINTS[1], cold)
    wide := SPARK_WIDE * (1 - 0.7 * cold)
    streak_draw(c, place - velocity * SPARK_STREAK, place, wide, tint, 1)
  }
}

@(private = "file")
embers_draw :: proc(c: ^Context, rules: ^game.State, time: f32) {
  if time >= EMBER_SECONDS {
    return
  }
  seed := rules.uses[.Brazier]
  drift := puff_drift(rules, rules.tick, spot_place(.Brazier, 0).xz)
  for index in 0 ..< EMBERS {
    values: [6]f32
    for &value, salt in values {
      value = random(index + seed * EMBERS, SALT + 20 + salt)
    }
    age := time - 0.35 * values[0]
    life := EMBER_SECONDS * (0.4 + 0.4 * values[1])
    if age < 0 || age >= life {
      continue
    }
    angle := math.TAU * values[2] + 2.4 * age
    away := 0.15 + 0.35 * values[3] * (1 + age)
    place := spot_place(.Brazier, EMBER_HEIGHT)
    place.x += math.cos(angle) * away + drift.x * age
    place.z += math.sin(angle) * away + drift.y * age
    place.y += (1.5 + 1.8 * values[4]) * age
    cold := age / life
    tint := math.lerp(SPARK_TINTS[0], SPARK_TINTS[1], cold)
    wide := 0.042 * (1 - 0.75 * cold)
    streak_draw(c, place - {0, 0.07, 0}, place, wide, tint, 1)
  }
}

@(private = "file")
drops_draw :: proc(c: ^Context, time: f32, seed: int) {
  if time >= DROP_SECONDS + 0.5 {
    return
  }
  for index in 0 ..< DROPS {
    values: [5]f32
    for &value, salt in values {
      value = random(index + seed * DROPS, SALT + 30 + salt)
    }
    age := time - DROP_SECONDS * values[0]
    if age < 0 {
      continue
    }
    velocity := [3]f32{0.3 * (values[1] - 0.5), 0, 0.3 * (values[4] - 0.5)}
    place := spot_place(.Pump, 0) + SPOUT
    lands := math.sqrt(2 * FALL * (SPOUT.y - PAD)) / FALL
    if age < lands {
      place += velocity * age
      place.y -= FALL * age * age / 2
      velocity.y -= FALL * age
    } else {
      place += velocity * lands
      place.y = PAD
      age -= lands
      angle := math.TAU * values[2]
      velocity = {math.cos(angle) * 0.9, 1.2 + values[3], math.sin(angle) * 0.9}
      place += velocity * age
      place.y -= FALL * age * age / 2
      velocity.y -= FALL * age
      if place.y < 0 {
        continue
      }
    }
    streak_draw(c, place - velocity * 0.03, place, 0.04, DROP_TINT, 0.25)
  }
}

@(private = "file")
casing_flight :: proc(casing: ^Casing) -> (rise, first, second: f32) {
  rise = CASING_RISE * (0.8 + 0.4 * random(casing.seed, SALT + 40))
  first = (rise + math.sqrt(rise * rise + 2 * FALL * CASING_HEIGHT)) / FALL
  second = 2 * CASING_BOUNCE * (FALL * first - rise) / FALL
  return rise, first, second
}

@(private)
casing_lands :: proc(casing: ^Casing) -> u64 {
  _, first, _ := casing_flight(casing)
  return casing.tick + u64(first * shared.TICKS_PER_SECOND)
}

@(private = "file")
casings_draw :: proc(c: ^Context, feel: ^Feel, rules: ^game.State) {
  for &casing in feel.casings {
    if casing.seed == 0 || casing.tick > rules.tick {
      continue
    }
    rise, first, second := casing_flight(&casing)
    time := seconds_since(c, rules, casing.tick)
    rolled := min(time, first) + 0.5 * clamp(time - first, 0, second)
    place := casing.at + casing.way * rolled
    height: f32
    if time < first {
      height = CASING_HEIGHT + rise * time - FALL * time * time / 2
    } else if time < first + second {
      hop := time - first
      height = FALL * hop * (second - hop) / 2
    }
    flat := clamp((time - first) / second, 0, 1)
    spin := math.TAU * random(casing.seed, SALT + 41) + 9 * rolled
    tilt := math.sin(17 * rolled) * (1 - flat)
    along := [3]f32{math.cos(spin), tilt, math.sin(spin)}
    along = linalg.normalize(along) * CASING_SIZE.y
    at := [3]f32{place.x, max(height, 0) + CASING_SIZE.x, place.y}
    streak_draw(c, at - along, at + along, CASING_SIZE.x, CASING_TINT, 0, shadowed = true)
    streak_draw(c, at - along * 1.15, at - along * 0.55, CASING_SIZE.x * 1.12, BRASS_TINT, 0)
  }
}

@(private = "file")
streak_draw :: proc(
  c: ^Context,
  from, to: [3]f32,
  wide: f32,
  tint: [3]f32,
  glow: f32,
  shadowed := false,
) {
  line := to - from
  length := max(linalg.length(line), 0.001)
  along := line / length
  across := linalg.normalize(linalg.cross(along, [3]f32{0.31, 0.17, 0.93}))
  other := linalg.cross(along, across)
  middle := (from + to) / 2
  long := length / 2 / ROCK_RADIUS
  size := wide / ROCK_RADIUS
  rows: [3][4]f32
  for row in 0 ..< 3 {
    rows[row] = {across[row] * size, along[row] * long, other[row] * size, middle[row]}
  }
  push(
    c,
    {
      rows = rows,
      tint = {tint.x, tint.y, tint.z, 1 + glow},
      id = DEBRIS_ID,
      custom = shared.LIQUID_CUSTOM,
      mesh = u32(mesh_index(c, "rock_0")),
      flags = {} if shadowed else {.No_Shadow},
    },
  )
}

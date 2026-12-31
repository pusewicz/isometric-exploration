package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
LIGHTS_ON :: 0.3
@(private = "file")
LIGHTS_OFF :: 10.4
@(private = "file")
LIGHTS_FADE :: 1.0
BEACON_TURN_SECONDS :: 2.0
BEACON_FLASHES :: 2
@(private = "file")
BEACON_LEAST :: 0.35
BEACONS :: 2
@(private = "file")
BEACON_FRONT :: 0.95
@(private = "file")
BLOOM_FRONT :: 0.50
@(private = "file")
BLOOM_NEARER :: 0.42
@(private = "file")
BEACON_RADIUS :: 9
@(private = "file")
BEACON_COLOR :: [3]f32{5.2, 0.30, 0.16}
@(private = "file")
BEAM_AWAY :: 3.4
@(private = "file")
BEAM_OUT :: 1.7
@(private = "file")
BEAM_RADIUS :: 7
@(private = "file")
BEAM_COLOR :: [3]f32{8.5, 0.42, 0.22}
@(private = "file")
BEAM_TINT :: [3]f32{1.6, 4.2, 3.6}
@(private = "file")
BLOOM_COLOR :: [3]f32{1.0, 0.10, 0.05}
@(private = "file")
BLOOM_POWER :: 2.0
@(private = "file")
DAY_POWER :: 1.9
@(private = "file")
PLUME_TINT :: [3]f32{0.86, 0.78, 0.72}
@(private = "file")
WHEEL_FROM :: 1.2
@(private = "file")
WHEEL_TO :: 2.5
@(private = "file")
WHEEL_TURNS :: 1.25
@(private = "file")
MOTOR_FROM :: 2.3
@(private = "file")
MOTOR_TO :: 7.6
@(private = "file")
MOTOR_DIES :: 6.9
@(private = "file")
JERK_SECONDS :: 0.3
JAM_FROM :: 4.9
JAM_TO :: 6.9
@(private = "file")
SHAKE :: [2]f32{0.035, 0.05}
@(private = "file")
DROP_FROM :: 7.4
@(private = "file")
DROP_GRAVITY :: 9.8
SLAM_AT :: 7.7
@(private = "file")
QUAKE_REACH :: [2]f32{0.18, 0.70}
@(private = "file")
QUAKE_SPEED :: [2]f32{7.3, 9.1}
@(private = "file")
QUAKE_CALMS :: 5.0
@(private = "file")
QUAKE_SECONDS :: 0.9
@(private = "file")
QUAKE_FELT :: [2]f32{10, 26}
@(private = "file")
SIREN_DUCK :: 0.75
@(private = "file")
SIREN_RETURNS :: 1.8
@(private = "file")
SIREN_FROM :: 0.5
@(private = "file")
SIREN_TO :: 10.2
@(private = "file")
SIREN_FADE :: 0.6
@(private = "file")
SIREN_HEARING :: 45
@(private = "file")
DOOR_FRONT :: 0.15
@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / 15
@(private = "file")
PLUME_SALT :: 5200
@(private = "file")
THIN_AGE :: 0.55
@(private = "file")
ROLL_AGE :: 0.15
@(private = "file")
STONES :: 22
@(private = "file")
STONE_FALL :: 9.0
@(private = "file")
STONES_GONE :: [2]f32{11.5, 12.8}
@(private = "file")
SHOWN_AROUND :: 14

@(private = "file")
Jerk :: struct {
  at:   f32,
  lift: f32,
}

@(private = "file", rodata)
JERKS := [?]Jerk{{3.0, 0.16}, {3.8, 0.33}, {4.6, 0.56}}

@(private = "file")
Plume_Kind :: enum {
  Seam,
  Sill,
  Roll,
}

@(private = "file")
Plume :: struct {
  kind:    Plume_Kind,
  at:      f32,
  over:    f32,
  count:   int,
  size:    f32,
  seconds: f32,
}

@(private = "file", rodata)
PLUMES := [?]Plume {
  {.Seam, 3.0, 0.25, 22, 1.3, 2.0},
  {.Sill, 3.0, 0.15, 14, 1.2, 1.7},
  {.Seam, 3.8, 0.25, 28, 1.4, 2.2},
  {.Sill, 3.8, 0.15, 18, 1.3, 1.9},
  {.Seam, 4.6, 0.30, 36, 1.5, 2.5},
  {.Sill, 4.6, 0.20, 22, 1.5, 2.2},
  {.Seam, 4.9, 2.00, 96, 1.6, 2.7},
  {.Sill, 4.9, 2.00, 60, 1.7, 2.6},
  {.Roll, SLAM_AT, 0.20, 100, 3.0, 5.1},
  {.Seam, SLAM_AT, 0.50, 56, 1.8, 3.4},
}

@(private = "file")
Cue :: struct {
  at:    f32,
  sound: Sound,
  gain:  f32,
  pitch: f32,
}

@(private = "file", rodata)
CUES := [?]Cue {
  {1.2, .Clank, 0.45, 1.25},
  {2.5, .Clank, 0.60, 0.90},
  {3.0, .Clank, 0.70, 0.80},
  {3.8, .Clank, 0.80, 0.74},
  {4.6, .Clank, 0.90, 0.68},
  {JAM_FROM, .Grind, 0.95, 1},
  {SLAM_AT, .Slam, 1, 1},
}

@(private = "file")
JAM_CUES :: 6

Bunker :: struct {
  on:    bool,
  lift:  f32,
  shake: [2]f32,
  wheel: f32,
  power: f32,
  turn:  f32,
}

@(private = "file")
seconds_of :: proc(ticks, step: int) -> f32 {
  return f32(ticks / step * step) * shared.TICK_SECONDS
}

@(private = "file")
fade :: proc(time, from, to, over: f32) -> f32 {
  return clamp((time - from) / over, 0, 1) * clamp((to + over - time) / over, 0, 1)
}

bunker_at :: proc(rules: ^game.State) -> (bunker: Bunker) {
  age, on := game.alarm_age(rules)
  if !on {
    return {}
  }
  bunker.on = true
  time := seconds_of(age, 1)
  bunker.power = fade(time, LIGHTS_ON, LIGHTS_OFF, LIGHTS_FADE)
  bunker.turn = time / BEACON_TURN_SECONDS * math.TAU
  beat := shared.TICKS_PER_SECOND / shared.RATES[rules.rate]
  time = seconds_of(age, beat)
  bunker.wheel = math.smoothstep(f32(WHEEL_FROM), WHEEL_TO, time) * WHEEL_TURNS * math.TAU
  below: f32
  for jerk in JERKS {
    part := math.smoothstep(jerk.at, jerk.at + JERK_SECONDS, time)
    bunker.lift += (jerk.lift - below) * part
    below = jerk.lift
  }
  if time >= JAM_FROM && time < JAM_TO {
    number := age / beat
    bunker.shake.x = (random(number, PLUME_SALT) * 2 - 1) * SHAKE.x
    bunker.shake.y = (random(number, PLUME_SALT + 1) * 2 - 1) * SHAKE.y
  }
  if time > DROP_FROM {
    fallen := time - DROP_FROM
    bunker.lift = max(bunker.lift - DROP_GRAVITY / 2 * fallen * fallen, 0)
  }
  return bunker
}

beacon_flash :: proc(bunker: ^Bunker, index: int) -> f32 {
  angle := bunker.turn * BEACON_FLASHES + f32(index) * math.PI
  part := 0.5 + 0.5 * math.cos(angle)
  return bunker.power * math.lerp(f32(BEACON_LEAST), 1, part * part)
}

@(private = "file")
rows_turn :: proc(rows: [3][4]f32, axis: [3]f32, angle: f32) -> (turned: [3][4]f32) {
  rotation := linalg.matrix3_rotate(angle, axis)
  for row, index in rows {
    side := row.xyz * rotation
    turned[index] = {side.x, side.y, side.z, row.w}
  }
  return turned
}

@(private = "file")
door_ways :: proc() -> (along, out: [2]f32) {
  along = linalg.normalize(game.LEVEL_DOOR.high - game.LEVEL_DOOR.low)
  return along, {-along.y, along.x}
}

@(private)
bunker_pose :: proc(
  bunker: ^Bunker,
  name: string,
  rows: [3][4]f32,
) -> (
  posed: [3][4]f32,
  tint: [3]f32,
  glow: f32,
) {
  posed = rows
  tint = {1, 1, 1}
  if !bunker.on {
    return posed, tint, 0
  }
  switch name {
  case "yonder_door", "yonder_sign", "yonder_wheel":
    if name == "yonder_wheel" {
      posed = rows_turn(rows, {0, 0, 1}, bunker.wheel)
    }
    along, _ := door_ways()
    posed[0].w += along.x * bunker.shake.x
    posed[1].w += bunker.lift + (bunker.shake.y if bunker.lift > 0 else 0)
    posed[2].w += along.y * bunker.shake.x
  case "yonder_beacon_0", "yonder_beacon_1":
    glow = beacon_flash(bunker, int(name[len(name) - 1] - '0'))
  case "yonder_beam_0", "yonder_beam_1":
    index := int(name[len(name) - 1] - '0')
    posed = rows_turn(rows, {0, 1, 0}, beam_angle(bunker, index))
    tint = linalg.lerp([3]f32{1, 1, 1}, BEAM_TINT, bunker.power)
    glow = bunker.power
  }
  return posed, tint, glow
}

@(private = "file")
beam_angle :: proc(bunker: ^Bunker, index: int) -> f32 {
  return bunker.turn + f32(index) * math.PI
}

@(private)
bunker_draw :: proc(c: ^Context, rules: ^game.State, bunker: ^Bunker, lamps: f32) {
  if !bunker.on {
    return
  }
  middle := (game.LEVEL_DOOR.low + game.LEVEL_DOOR.high) / 2
  away := linalg.abs(middle - rules.camera.value) - game.VIEW_REACH
  if !rules.turning && max(away.x, away.y) > SHOWN_AROUND {
    return
  }
  if bunker.power > 0 {
    for index in 0 ..< BEACONS {
      beacon_light(c, bunker, index, lamps)
    }
  }
  plumes_draw(c, rules)
  stones_draw(c, rules)
}

@(private = "file")
beacon_light :: proc(c: ^Context, bunker: ^Bunker, index: int, lamps: f32) {
  name := "yonder_beam_0" if index == 0 else "yonder_beam_1"
  rows := rows_turn(node_rows(c, name), {0, 1, 0}, beam_angle(bunker, index))
  base := [3]f32{rows[0].w, rows[1].w, rows[2].w}
  way := linalg.normalize([3]f32{rows[0].x, rows[1].x, rows[2].x})
  out := linalg.normalize([3]f32{rows[0].y, rows[1].y, rows[2].y})
  flash := beacon_flash(bunker, index)
  power := lamps * math.lerp(f32(DAY_POWER), 1, c.day.lit)
  front := base + out * BEACON_FRONT
  light(c, front, BEACON_RADIUS, BEACON_COLOR * flash * power)
  beam := base + way * BEAM_AWAY + out * BEAM_OUT
  light(c, beam, BEAM_RADIUS, BEAM_COLOR * bunker.power * power, shadow = true)
  bloom := base + out * BLOOM_FRONT
  bloom += [3]f32{0, shared.PITCH_SINE, shared.PITCH_COSINE} * BLOOM_NEARER
  draw(
    c,
    "flame",
    {at = bloom, tint = BLOOM_COLOR, custom = BLOOM_POWER * flash, flags = {.Glowing}},
  )
}

@(private = "file")
plumes_draw :: proc(c: ^Context, rules: ^game.State) {
  ticks, _ := game.alarm_age(rules)
  time := seconds_of(ticks, SHOWN_TICKS)
  start := rules.tick - u64(ticks)
  along, out := door_ways()
  door := game.LEVEL_DOOR
  middle := (door.low + door.high) / 2
  wide := linalg.length(door.high - door.low)
  drift := puff_drift(rules, start, middle) * 0.5
  darkness := 1 - 0.2 * rules.sky.wetness
  for plume, number in PLUMES {
    first: f32 = ROLL_AGE if plume.kind == .Roll else THIN_AGE
    if time < plume.at || time > plume.at + plume.over + plume.seconds {
      continue
    }
    for index in 0 ..< plume.count {
      values: [6]f32
      for &value, salt in values {
        value = random(index + number * 100, PLUME_SALT + 10 + salt)
      }
      passed := time - plume.at - plume.over * f32(index) / f32(plume.count)
      age := passed / (plume.seconds * (0.6 + 0.4 * values[0]))
      if passed < 0 || age >= PUFF_OLDEST {
        continue
      }
      spread := 1 - math.exp(-1.7 * passed)
      side := (values[1] - 0.5) * wide
      ahead := f32(DOOR_FRONT)
      height: f32
      size := plume.size * (0.35 + 0.25 * values[2] + 0.6 * spread)
      switch plume.kind {
      case .Seam:
        sink := (0.8 + 2.0 * values[3]) * passed + 0.6 * passed * passed
        height = max(door.top - sink, size * 0.35)
        landed := max(sink - door.top, 0)
        ahead += (0.2 + 0.8 * values[4]) * spread + min(landed, 2) * 0.4
      case .Sill:
        ahead += (0.4 + 2.2 * values[3]) * spread
        height = size * 0.35 + 0.5 * values[4] * spread
      case .Roll:
        ahead += (0.6 + 6.2 * values[3] * values[3]) * spread
        side += (values[1] - 0.5) * 3.0 * spread
        height = size * 0.32 + 1.6 * values[4] * (1 - math.exp(-0.8 * passed))
      }
      side += (values[5] - 0.5) * 0.8 * spread
      place := middle + along * side + out * ahead + drift * passed
      puff_draw(
        c,
        {place.x, height, place.y},
        size,
        SMOKE_KIND + math.lerp(first, 1, age),
        values[0],
        PLUME_TINT * darkness,
      )
    }
  }
}

@(private = "file")
stones_draw :: proc(c: ^Context, rules: ^game.State) {
  ticks, _ := game.alarm_age(rules)
  time := seconds_of(ticks, shared.TICKS_PER_SECOND / shared.RATES[rules.rate])
  along, out := door_ways()
  door := game.LEVEL_DOOR
  mesh := mesh_index(c, "rock_0")
  left := 1 - math.smoothstep(f32(STONES_GONE[0]), STONES_GONE[1], time)
  for index in 0 ..< STONES {
    values: [6]f32
    for &value, salt in values {
      value = random(index, PLUME_SALT + 40 + salt)
    }
    passed := time - math.lerp(f32(JERKS[1].at), 7.8, values[0])
    if passed < 0 || left <= 0 {
      continue
    }
    landing := math.sqrt(2 * door.top / STONE_FALL)
    height := max(door.top - STONE_FALL / 2 * passed * passed, 0)
    rolled := clamp(passed - landing, 0, 0.5)
    if rolled > 0 && rolled < 0.5 {
      height = 0.35 * math.sin(rolled * math.TAU)
    }
    flown := min(passed, landing) * 0.35 + rolled * (0.6 + 1.4 * values[2])
    place := linalg.lerp(door.low, door.high, values[1]) + out * (DOOR_FRONT + 0.1 + flown)
    place += along * (values[3] - 0.5) * rolled
    turned := flown * 6 * (0.5 + values[4])
    draw(
      c,
      mesh,
      {
        at = {place.x, height + 0.03, place.y},
        turn = {turned, math.TAU * values[5], turned * 0.6},
        scale = (0.14 + 0.28 * values[4] * values[4]) * left,
        id = DEBRIS_ID,
      },
    )
  }
}

@(private)
bunker_cues :: proc(rules: ^game.State) -> int {
  ticks, on := game.alarm_age(rules)
  if !on {
    return 0
  }
  count := 0
  for cue in CUES {
    count += int(seconds_of(ticks, 1) >= cue.at)
  }
  return count
}

@(private)
bunker_quake :: proc(rules: ^game.State) -> [2]f32 {
  age, on := game.alarm_age(rules)
  time := seconds_of(age, 1) - SLAM_AT
  if !on || time < 0 || time >= QUAKE_SECONDS {
    return {}
  }
  middle := (game.LEVEL_DOOR.low + game.LEVEL_DOOR.high) / 2
  away := linalg.length(middle - rules.camera.value)
  felt := 1 - math.smoothstep(f32(QUAKE_FELT[0]), QUAKE_FELT[1], away)
  power := felt * math.exp(-QUAKE_CALMS * time) * (1 - time / QUAKE_SECONDS)
  side := math.sin(time * QUAKE_SPEED.x * math.TAU)
  down := math.cos(time * QUAKE_SPEED.y * math.TAU)
  return QUAKE_REACH * power * {side, down}
}

bunker_jams :: proc(state: ^State, rules: ^game.State) -> bool {
  if state.cues >= JAM_CUES || bunker_cues(rules) < JAM_CUES {
    return false
  }
  gain, _ := hear(rules, game.hex_place(game.LEVEL_SPOTS[.Door].at))
  return gain > 0
}

@(private)
bunker_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame, loop: int) {
  ticks, on := game.alarm_age(rules)
  if !on {
    return
  }
  time := seconds_of(ticks, 1)
  middle := (game.LEVEL_DOOR.low + game.LEVEL_DOOR.high) / 2
  gain, pan := hear(rules, middle)
  away := linalg.length(middle - rules.camera.value)
  far := clamp(1 - away / SIREN_HEARING, 0, 1)
  siren := fade(time, SIREN_FROM, SIREN_TO, SIREN_FADE) * far * far
  if time >= SLAM_AT {
    siren *= 1 - SIREN_DUCK * math.exp(-SIREN_RETURNS * (time - SLAM_AT))
  }
  if siren > 0 {
    shared.frame_loop(
      frame,
      loop,
      int(Sound.Siren),
      group = .Effects,
      gain = siren * 0.55,
      pan = pan,
    )
  }
  motor := fade(time, MOTOR_FROM, MOTOR_TO - 0.3, 0.3) * gain
  if motor > 0 {
    strain := math.smoothstep(f32(JAM_FROM), JAM_FROM + 0.8, time)
    dying := clamp((time - MOTOR_DIES) / (MOTOR_TO - MOTOR_DIES), 0, 1)
    shared.frame_loop(
      frame,
      loop + 1,
      int(Sound.Motor),
      group = .Effects,
      gain = motor * 0.6,
      pan = pan,
      pitch = (1 - 0.22 * strain) * (1 - 0.6 * dying),
    )
  }
  for index in state.cues ..< bunker_cues(rules) {
    cue := CUES[index]
    heard := max(gain, far * far) if cue.sound == .Slam else gain
    shared.frame_sound(
      frame,
      int(cue.sound),
      gain = heard * cue.gain,
      pan = pan,
      pitch = cue.pitch,
    )
  }
}

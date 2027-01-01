package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
KICK_STEP :: 1.0 / 240
@(private = "file")
KICK_STIFF :: 30
@(private = "file")
KICK_CALM :: 0.38
@(private = "file")
KICK_LIMIT :: 0.3
@(private = "file")
SHOT_KICK :: 9
@(private = "file")
DEPTH_KICK :: 1.7
@(private = "file")
SHAKE_REACH :: [2]f32{0.17, 0.36}
@(private = "file")
SHAKE_CALMS :: 1.9
@(private = "file")
HIT_SHAKE :: 0.62
@(private = "file")
DEADLY_SHAKE :: 0.95
@(private = "file")
THUNDER_SHAKE :: 0.6
@(private = "file")
BELL_SHAKE :: 0.35
@(private = "file")
STILL :: 0.94
@(private = "file")
HURT_SECONDS :: 0.7
@(private = "file")
DUCK_SECONDS :: 0.45
@(private = "file")
DUCK_DEPTH :: 0.65
@(private = "file")
TRAIL_WAIT :: 0.4
@(private = "file")
TRAIL_SPEED :: 26
@(private = "file")
BEAT_TICKS :: 57
@(private = "file")
LOW_HEALTH :: 0.34
@(private = "file")
EDGE_STEPS :: 12
@(private = "file")
EDGE_STEP :: 3
@(private = "file")
EDGE_COLOR :: [3]f32{0.40, 0.01, 0.01}
@(private = "file")
BAR_PART :: 0.075
@(private = "file")
CINEMA_BAR_PART :: 0.11
@(private = "file")
BANNER_IN :: 0.16
@(private = "file")
BANNER_OUT :: 0.3
@(private = "file")
BANNER_TOP :: 0.2
@(private = "file")
BANNER_SLIDE :: 26
@(private = "file")
REASON_SECONDS :: 1.1
@(private = "file")
RING_SECONDS :: 0.3
@(private = "file")
RING_GROWS :: 0.9
@(private = "file")
RELOAD_OPENS :: 9 * shared.TICKS_PER_SECOND / game.UNITS_PER_SECOND
@(private)
MAX_CASINGS :: 12

@(private)
Pause :: struct {
  age:   f32,
  still: f32,
  slow:  f32,
  ease:  f32,
  depth: f32,
}

@(private = "file")
Banner :: struct {
  text:    Text,
  age:     f32,
  seconds: f32,
}

@(private = "file", rodata)
HIT_PAUSE := Pause {
  still = 0.07,
  ease  = 0.12,
  depth = 0.5,
}
@(private = "file", rodata)
HURT_PAUSE := Pause {
  still = 0.045,
  ease  = 0.08,
  depth = 0.4,
}
@(private = "file", rodata)
DEADLY_PAUSE := Pause {
  still = 0.10,
  slow  = 0.65,
  ease  = 0.45,
  depth = 0.72,
}
@(private = "file", rodata)
CINEMA_PAUSE := Pause {
  still = 0.12,
  slow  = 4.0,
  ease  = 1.0,
  depth = 0.78,
}

@(private)
Casing :: struct {
  tick: u64,
  at:   [2]f32,
  way:  [2]f32,
  seed: int,
}

@(private)
Feel :: struct {
  ready:       bool,
  kick:        [2]f32,
  speed:       [2]f32,
  shake:       f32,
  time:        f32,
  pause:       Pause,
  cinema:      Cinema,
  hurt:        f32,
  duck:        f32,
  health:      [game.Actor_Id]f32,
  trail:       [game.Actor_Id]f32,
  turn:        game.Actor_Id,
  banner:      Banner,
  reason:      Text,
  reason_age:  f32,
  reason_at:   [2]f32,
  ring:        game.Hex,
  ring_age:    f32,
  used:        [game.Spot_Kind]Maybe(u64),
  casings:     [MAX_CASINGS]Casing,
  casing_last: int,
}

@(private)
feel_update :: proc(
  state: ^State,
  rules: ^game.State,
  input: ^shared.View_Input,
  moves: bool,
  frame: ^shared.Frame,
) {
  feel := &state.feel
  if !feel.ready {
    feel^ = {
      ready      = true,
      turn       = rules.fight.turn,
      reason_age = REASON_SECONDS,
      ring_age   = RING_SECONDS,
    }
    for id in game.FIGHTERS {
      feel.health[id] = f32(rules.actors[id].health)
    }
  }
  feel_settle(feel, rules, input.seconds)
  feel_events(state, rules, moves)
  cinema_update(feel, rules, input)
  frame.slowness = pause_depth(&feel.pause)
}

@(private = "file")
feel_settle :: proc(feel: ^Feel, rules: ^game.State, seconds: f32) {
  feel.time += seconds
  if feel.time >= TIME_WRAP * shared.TICK_SECONDS {
    feel.time = 0
  }
  feel.pause.age += seconds
  feel.banner.age += seconds
  feel.reason_age += seconds
  feel.ring_age += seconds
  feel.shake = max(feel.shake - SHAKE_CALMS * seconds, 0)
  feel.hurt = max(feel.hurt - seconds / HURT_SECONDS, 0)
  feel.duck *= math.exp(-seconds / DUCK_SECONDS)
  if feel.cinema.on {
    feel.duck = max(feel.duck, 0.6 * feel.cinema.blend)
  }
  steps := int(math.ceil(seconds / KICK_STEP))
  for _ in 0 ..< steps {
    part := seconds / f32(steps)
    pull := -feel.kick * KICK_STIFF * KICK_STIFF - feel.speed * 2 * KICK_CALM * KICK_STIFF
    feel.speed += pull * part
    feel.kick += feel.speed * part
  }
  for id in game.FIGHTERS {
    health := f32(rules.actors[id].health)
    if health >= feel.health[id] {
      feel.health[id] = health
      feel.trail[id] = TRAIL_WAIT
      continue
    }
    feel.trail[id] -= seconds
    if feel.trail[id] <= 0 {
      feel.health[id] = max(feel.health[id] - TRAIL_SPEED * seconds, health)
    }
  }
}

@(private = "file")
feel_events :: proc(state: ^State, rules: ^game.State, moves: bool) {
  feel := &state.feel
  fight := &rules.fight
  if fight.shots != state.shots {
    feel_shot(feel, rules, moves)
  }
  if fight.reloads != state.reloads {
    casings_throw(feel, rules)
  }
  if thunders(rules) > state.thunders {
    feel.shake = max(feel.shake, THUNDER_SHAKE * (1 - rules.sky.strike.away))
  }
  for &used, spot in feel.used {
    if rules.uses[spot] != state.uses[spot] {
      used = rules.tick
      if spot == .Bell {
        near, _ := hear(rules, game.hex_place(game.LEVEL_SPOTS[.Bell].at))
        feel.shake = max(feel.shake, BELL_SHAKE * near)
      }
    }
  }
  if fight.wins != state.wins {
    feel.banner = {.Banner_Won, 0, 2.4}
  } else if fight.phase == .Fighting && state.phase == .Quiet {
    feel.banner = {.Banner_Ambush, 0, 1.6}
  } else if fight.phase == .Fighting && (fight.turn != feel.turn || state.phase == .Lost) {
    feel.banner = {.Your_Turn if fight.turn == game.PLAYER else .Raider_Turn, 0, 0.85}
  }
  feel.turn = fight.turn
}

@(private = "file")
feel_shot :: proc(feel: ^Feel, rules: ^game.State, moves: bool) {
  shot := &rules.fight.shot
  ahead := shot_way(shot)
  feel.duck = 1
  feel.speed -= ahead * {1, DEPTH_KICK} * SHOT_KICK
  if !shot.hit {
    return
  }
  deadly := shot_kills(rules)
  feel.shake = DEADLY_SHAKE if deadly else HIT_SHAKE
  feel.pause = HIT_PAUSE if shot.shooter == game.PLAYER else HURT_PAUSE
  if deadly {
    feel.pause = CINEMA_PAUSE if moves else DEADLY_PAUSE
    if moves {
      cinema_start(&feel.cinema, rules)
    }
  }
  if shot.shooter != game.PLAYER {
    feel.hurt = 1
  }
}

@(private)
shot_way :: proc(shot: ^game.Shot) -> [2]f32 {
  return linalg.normalize0(game.hex_place(shot.target) - game.hex_place(shot.from))
}

@(private)
shot_kills :: proc(rules: ^game.State) -> bool {
  shot := &rules.fight.shot
  return shot.hit && rules.actors[game.fight_enemy(shot.shooter)].health <= 0
}

@(private = "file")
pause_depth :: proc(pause: ^Pause) -> f32 {
  if pause.still <= 0 {
    return 0
  }
  if pause.age < pause.still {
    return STILL
  }
  past := pause.age - pause.still - pause.slow
  return pause.depth * (1 - math.smoothstep(f32(0), pause.ease, past))
}

@(private)
feel_shift :: proc(feel: ^Feel) -> [2]f32 {
  t := feel.time
  side := 0.6 * math.sin(t * 71) + 0.4 * math.sin(t * 113 + 1.3)
  down := 0.6 * math.sin(t * 83 + 0.7) + 0.4 * math.sin(t * 127 + 2.1)
  kick := linalg.clamp(feel.kick, -KICK_LIMIT, KICK_LIMIT)
  return kick + SHAKE_REACH * feel.shake * feel.shake * {side, down}
}

@(private)
feel_duck :: proc(feel: ^Feel) -> f32 {
  return 1 - DUCK_DEPTH * feel.duck
}

@(private)
heart_is_low :: proc(rules: ^game.State) -> bool {
  health := f32(rules.actors[game.PLAYER].health)
  return(
    rules.fight.phase == .Fighting &&
    health > 0 &&
    health <= LOW_HEALTH * f32(game.FULL_HEALTH[game.PLAYER]) \
  )
}

@(private)
heart_beats :: proc(rules: ^game.State, seen: u64) -> bool {
  return heart_is_low(rules) && rules.tick / BEAT_TICKS > seen / BEAT_TICKS
}

@(private = "file")
casings_throw :: proc(feel: ^Feel, rules: ^game.State) {
  actor := &rules.actors[rules.fight.turn]
  ahead := linalg.normalize(game.direction_step(actor.facing))
  across := [2]f32{-ahead.y, ahead.x}
  for index in 0 ..< game.FULL_SHELLS - actor.shells {
    seed := feel.casing_last
    spread := random(seed, 7710) - 0.5
    feel.casings[seed % MAX_CASINGS] = {
      tick = rules.tick + RELOAD_OPENS + u64(index * 4),
      at   = game.actor_place(actor) + ahead * 0.35,
      way  = across * (0.55 + 0.4 * random(seed, 7711)) + ahead * spread * 0.9,
      seed = seed + 1,
    }
    feel.casing_last += 1
  }
}

@(private)
feel_refuse :: proc(feel: ^Feel, refusal: game.Refusal, at: [2]f32) -> bool {
  #partial switch refusal {
  case .No_Way, .No_Sight, .No_Shells, .No_Points:
    feel.reason = REFUSAL_TEXTS[refusal]
    feel.reason_age = 0
    feel.reason_at = at
    return true
  }
  return false
}

@(private)
feel_ring :: proc(feel: ^Feel, hex: game.Hex) {
  feel.ring = hex
  feel.ring_age = 0
}

@(private)
ring_draw :: proc(feel: ^Feel, eye: ^Eye, frame: ^shared.Frame) {
  if feel.ring_age >= RING_SECONDS || eye.bent {
    return
  }
  part := feel.ring_age / RING_SECONDS
  grown := 1 + RING_GROWS * (1 - (1 - part) * (1 - part))
  cursor := Cursor{.Walk, true, feel.ring}
  cursor_place(eye, cursor, frame, grown, {1, 1, 1, 0.9 * (1 - part)})
}

@(private)
feel_draw :: proc(
  feel: ^Feel,
  rules: ^game.State,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  power := 0.75 * feel.hurt * feel.hurt
  if heart_is_low(rules) {
    since := f32(rules.tick % BEAT_TICKS) / BEAT_TICKS
    power = max(power, 0.16 + 0.22 * math.exp(-4 * since))
  }
  edge_draw(frame, power)
  bars_draw(&feel.pause, CINEMA_BAR_PART if feel.cinema.on else BAR_PART, frame)
  if rules.fight.phase != .Lost {
    banner_draw(&feel.banner, areas, language, frame)
  }
}

@(private)
reason_draw :: proc(
  feel: ^Feel,
  rules: ^game.State,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if feel.reason_age < REASON_SECONDS && rules.fight.phase == .Fighting {
    jolt := 3 * math.sin(feel.reason_age * 50) * math.exp(-9 * feel.reason_age)
    at := feel.reason_at + {math.floor(jolt + 0.5), -6}
    label_draw(frame, areas, at, TEXTS[language][feel.reason], ACCENT)
  }
}

@(private = "file")
edge_draw :: proc(frame: ^shared.Frame, power: f32) {
  if power < 0.02 {
    return
  }
  canvas := shared.world_canvas(frame)
  for step in 0 ..< EDGE_STEPS {
    near := 1 - f32(step) / EDGE_STEPS
    color := shared.Color{EDGE_COLOR.r, EDGE_COLOR.g, EDGE_COLOR.b, power * near * near}
    low := f32(step * EDGE_STEP)
    size := canvas - 2 * low
    draw_box(frame, low, {size.x, EDGE_STEP}, color)
    draw_box(frame, {low, low + size.y - EDGE_STEP}, {size.x, EDGE_STEP}, color)
    sides := [2]f32{EDGE_STEP, size.y - 2 * EDGE_STEP}
    draw_box(frame, {low, low + EDGE_STEP}, sides, color)
    draw_box(frame, {low + size.x - EDGE_STEP, low + EDGE_STEP}, sides, color)
  }
}

@(private = "file")
bars_draw :: proc(pause: ^Pause, part: f32, frame: ^shared.Frame) {
  end := pause.still + pause.slow + pause.ease
  if pause.slow <= 0 || pause.age >= end {
    return
  }
  shown := math.smoothstep(f32(0), 0.18, pause.age)
  shown *= 1 - math.smoothstep(end - 0.35, end, pause.age)
  canvas := shared.world_canvas(frame)
  high := math.floor(canvas.y * part * shown)
  if high >= 1 {
    draw_box(frame, {}, {canvas.x, high}, {0, 0, 0, 1})
    draw_box(frame, {0, canvas.y - high}, {canvas.x, high}, {0, 0, 0, 1})
  }
}

@(private = "file")
banner_draw :: proc(
  banner: ^Banner,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if banner.age >= banner.seconds {
    return
  }
  arrives := 1 - math.smoothstep(f32(0), BANNER_IN, banner.age)
  leaves := math.smoothstep(banner.seconds - BANNER_OUT, banner.seconds, banner.age)
  shown := (1 - arrives) * (1 - leaves)
  text := TEXTS[language][banner.text]
  canvas := shared.world_canvas(frame)
  scale := big_scale(text, canvas.x, 3 if banner.seconds > 1.5 else 2)
  size := [2]f32{text_width(text), GLYPH_EXTENT.y} * scale
  top := math.floor(canvas.y * BANNER_TOP)
  high := math.floor((size.y + 10) * (0.3 + 0.7 * shown))
  middle := top + math.floor(size.y / 2)
  draw_box(
    frame,
    {0, middle - math.floor(high / 2)},
    {canvas.x, high},
    {BACK_COLOR.r, BACK_COLOR.g, BACK_COLOR.b, 0.72 * shown},
  )
  room := max((canvas.x - size.x) / 2 - scale, 0)
  slide := min(BANNER_SLIDE, room) * (leaves - arrives)
  left := math.floor((canvas.x - size.x) / 2 + slide)
  color := LIGHT if banner.text == .Raider_Turn else ACCENT
  color.a = shown
  draw_big(frame, text, {left, top}, scale, color)
  append(areas, Box{{left, top}, size + scale})
}

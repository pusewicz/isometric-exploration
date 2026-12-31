package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private)
HAUNTS :: len(game.LEVEL_HAUNTS)
@(private = "file")
HAUNT_STEP :: 7
@(private)
JOKES :: 12
@(private = "file")
JOKE_STEP :: 5
@(private = "file")
DRIFT_TICKS :: 10 * shared.TICKS_PER_SECOND
@(private = "file")
SETUP_TICKS :: 4 * shared.TICKS_PER_SECOND
@(private = "file")
END_TICKS :: 3 * shared.TICKS_PER_SECOND
@(private)
LAUGH_TICKS :: 7 * shared.TICKS_PER_SECOND
@(private = "file")
BREATH_TICKS :: 2 * shared.TICKS_PER_SECOND
@(private = "file")
JOKE_TICKS :: SETUP_TICKS + END_TICKS + LAUGH_TICKS + BREATH_TICKS
@(private)
VISIT_TICKS :: DRIFT_TICKS + JOKE_TICKS
@(private = "file")
CRY_TICKS :: 5 * shared.TICKS_PER_SECOND / 4
@(private = "file")
TURN_PART :: 0.16
@(private = "file")
ASIDE :: 2.2
@(private = "file")
ASIDE_SALT :: 5200
@(private = "file")
BOB_TICKS :: 3 * shared.TICKS_PER_SECOND
@(private = "file")
BOB_HEIGHT :: 0.05
@(private = "file")
FLOAT_HEIGHT :: 0.06
@(private)
GHOST_HEIGHT :: 2.4
@(private = "file")
GHOST_MIDDLE :: 1.15
@(private = "file")
TRAIL_REACH :: 6
@(private = "file")
GHOST_REACH :: 0.9
@(private = "file")
GHOST_COLOR :: shared.Color{0.62, 0.86, 1, 1}
@(private = "file")
GHOST_LIGHT :: [3]f32{0.16, 0.36, 0.85}

#assert(HAUNTS % HAUNT_STEP != 0 && HAUNTS % (HAUNT_STEP + 1) != 0)
#assert(JOKES % JOKE_STEP != 0 && JOKES % (JOKE_STEP + 1) == 0)

Ghost_Mood :: enum {
  Drift,
  Setup,
  End,
  Laugh,
  Breath,
}

@(private = "file", rodata)
GHOST_CLIPS := [Ghost_Mood]string {
  .Drift  = "ghost_float",
  .Setup  = "ghost_tell",
  .End    = "ghost_tell",
  .Laugh  = "ghost_laugh",
  .Breath = "ghost_float",
}

@(private = "file", rodata)
CLIP_TICKS := [Ghost_Mood]u64 {
  .Drift  = 3 * shared.TICKS_PER_SECOND,
  .Setup  = 3 * shared.TICKS_PER_SECOND,
  .End    = 3 * shared.TICKS_PER_SECOND,
  .Laugh  = 8 * shared.TICKS_PER_SECOND / 5,
  .Breath = 3 * shared.TICKS_PER_SECOND,
}

Ghost :: struct {
  visit: u64,
  mood:  Ghost_Mood,
  age:   u64,
  place: [3]f32,
  yaw:   f32,
}

@(private)
ghost_at :: proc(tick: u64) -> (ghost: Ghost) {
  ghost.visit = tick / VISIT_TICKS
  ghost.mood, ghost.age = mood_of(tick % VISIT_TICKS)
  from, to := haunt(ghost.visit + HAUNTS * HAUNTS - 1), haunt(ghost.visit)
  way := to - from
  side := linalg.normalize([2]f32{-way.y, way.x})
  side *= (random(int(ghost.visit % TIME_WRAP), ASIDE_SALT) * 2 - 1) * ASIDE
  part := f32(1)
  if ghost.mood == .Drift {
    part = f32(ghost.age) / DRIFT_TICKS
    along := way * smooth_slope(part) + side * math.PI * math.cos(math.PI * part)
    turned := math.smoothstep(f32(0), TURN_PART, part)
    turned *= 1 - math.smoothstep(1 - TURN_PART, f32(1), part)
    ghost.yaw = math.atan2(along.x, along.y) * turned
  }
  place := from + way * math.smoothstep(f32(0), 1, part) + side * math.sin(math.PI * part)
  bob := math.sin(math.TAU * f32(tick % BOB_TICKS) / BOB_TICKS)
  ghost.place = {place.x, FLOAT_HEIGHT + BOB_HEIGHT * bob, place.y}
  return ghost
}

@(private = "file")
smooth_slope :: proc(part: f32) -> f32 {
  return 6 * part * (1 - part)
}

@(private = "file")
mood_of :: proc(age: u64) -> (mood: Ghost_Mood, rest: u64) {
  lengths := [Ghost_Mood]u64 {
    .Drift  = DRIFT_TICKS,
    .Setup  = SETUP_TICKS,
    .End    = END_TICKS,
    .Laugh  = LAUGH_TICKS,
    .Breath = BREATH_TICKS,
  }
  rest = age
  for length, one in lengths {
    if rest < length {
      return one, rest
    }
    rest -= length
  }
  return .Breath, 0
}

@(private = "file")
haunt :: proc(visit: u64) -> [2]f32 {
  return game.hex_place(game.LEVEL_HAUNTS[(visit * HAUNT_STEP + visit / HAUNTS) % HAUNTS])
}

@(private)
ghost_line :: proc(ghost: ^Ghost) -> (text: Text, ok: bool) {
  joke := Text((ghost.visit * JOKE_STEP + ghost.visit / JOKES) % JOKES * 2)
  switch ghost.mood {
  case .Drift:
    return nil, false
  case .Setup:
    return .Joke_1_Setup + joke, true
  case .End:
    return .Joke_1_End + joke, true
  case .Laugh:
    return .Joke_Ha_1 + Text((ghost.age / CRY_TICKS + ghost.visit) % 3), true
  case .Breath:
    return .Joke_Get_It, true
  }
  return nil, false
}

@(private = "file")
ghost_is_calm :: proc(rules: ^game.State) -> bool {
  return rules.pinned || rules.fight.phase == .Quiet
}

@(private)
ghost_is_near :: proc(stage: ^shared.Stage, rules: ^game.State) -> bool {
  offset := linalg.abs(ghost_at(rules.tick).place.xz - rules.camera.value)
  reach := game.VIEW_REACH + keep_reach(stage) + TRAIL_REACH
  return rules.turning || (offset.x < reach.x && offset.y < reach.y)
}

@(private)
ghost_draw :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  if !ghost_is_near(c.stage, rules) {
    return
  }
  step := u64(shared.TICKS_PER_SECOND / shared.RATES[rules.rate])
  tick := rules.tick - rules.tick % step
  ghost := ghost_at(tick)
  mood := ghost.mood if ghost_is_calm(rules) else .Drift
  mesh := mesh_index(c, GHOST_CLIPS[mood])
  length := CLIP_TICKS[mood]
  frame := int(tick % length) * mesh_frames(c, mesh) / int(length)
  draw(
    c,
    mesh,
    {
      at = ghost.place,
      turn = {0, ghost.yaw, 0},
      tint = [3]f32{1, 1, 1} * knob(c, "Ghost", "Brightness", 1, 0, 3),
      frame = frame,
      flags = {.Ghostly},
    },
  )
  middle := ghost.place + {0, GHOST_MIDDLE, 0}
  c.stage.ghost = {
    low  = ghost.place - {GHOST_REACH, 0, GHOST_REACH},
    high = ghost.place + {GHOST_REACH, GHOST_HEIGHT, GHOST_REACH},
  }
  if c.day.lit > 0 {
    light(c, middle, 5, GHOST_LIGHT * lamps * c.day.lit)
  }
}

@(private)
ghost_speak :: proc(
  rules: ^game.State,
  eye: ^Eye,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if rules.pinned || rules.fight.phase != .Quiet || eye.bent {
    return
  }
  ghost := ghost_at(rules.tick)
  text, ok := ghost_line(&ghost)
  place := ghost.place.xz
  if !ok || !game.is_near_camera(rules, game.hex_from_place(place)) {
    return
  }
  head := eye_canvas(eye, {place.x, GHOST_HEIGHT, place.y})
  label_draw(frame, areas, head, TEXTS[language][text], GHOST_COLOR, side = .Above)
}

@(private)
ghost_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  laughs := ghost_laughs(rules.tick)
  if rules.pinned || rules.fight.phase != .Quiet || laughs != state.laughs + 1 {
    return
  }
  ghost := ghost_at(rules.tick)
  gain, pan := hear(rules, ghost.place.xz)
  shared.frame_sound(frame, int(Sound.Ghost_Laugh), gain = gain * 0.8, pan = pan)
}

@(private)
ghost_laughs :: proc(tick: u64) -> u64 {
  return (tick + VISIT_TICKS - DRIFT_TICKS - SETUP_TICKS - END_TICKS) / VISIT_TICKS
}

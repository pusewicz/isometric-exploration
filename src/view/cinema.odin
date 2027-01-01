package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
MOVE_IN_SECONDS :: 1.5
@(private = "file")
MOVE_OUT_SECONDS :: 1.2
@(private = "file")
ZOOM :: 1.45
@(private = "file")
ZOOM_CREEP :: 0.06
@(private = "file")
SWINGS :: [?]f32{0.4, 0.75, 1.1}
@(private = "file")
CLEAR_REACH :: 9
@(private = "file")
SHOOTER_COSINE :: 0.6
@(private = "file")
SWING_CREEP :: 0.05
@(private = "file")
TILT :: -0.10
@(private = "file")
STANDING_MIDDLE :: 1.15
@(private = "file")
LYING_MIDDLE :: 0.35
@(private = "file")
SKIP_AFTER :: 0.5
@(private = "file")
SMOOTH_CLIPS :: bit_set[game.Activity]{.Shoot, .Hurt, .Fall}

@(private)
Cinema :: struct {
  on:     bool,
  who:    game.Actor_Id,
  age:    f32,
  moved:  f32,
  blend:  f32,
  at:     [2]f32,
  height: f32,
  yaw:    f32,
}

@(private)
cinema_start :: proc(cinema: ^Cinema, rules: ^game.State) {
  shot := &rules.fight.shot
  way := shot_way(shot)
  cinema^ = {
    on  = true,
    who = game.fight_enemy(shot.shooter),
    yaw = yaw_choose(game.hex_place(shot.target) + way, way),
  }
}

@(private = "file")
yaw_choose :: proc(at, way: [2]f32) -> (best: f32) {
  least := max(f32)
  for swing in SWINGS {
    for side in ([2]f32{1, -1}) {
      yaw := swing * side
      back := [2]f32{math.sin(yaw), math.cos(yaw)}
      hidden := swing + 2 * max(-linalg.dot(back, way) - SHOOTER_COSINE, 0)
      for step in 2 ..= 2 * CLEAR_REACH {
        away := f32(step) / 2
        if game.level_is_tall(game.hex_from_place(at + back * away)) {
          hidden += 1 - away / (CLEAR_REACH + 1)
        }
      }
      if hidden < least {
        least = hidden
        best = yaw
      }
    }
  }
  return best
}

@(private)
cinema_update :: proc(feel: ^Feel, rules: ^game.State, input: ^shared.View_Input) {
  cinema := &feel.cinema
  if !cinema.on {
    return
  }
  pause := &feel.pause
  cinema.age += input.seconds
  fell := cinema.who == game.PLAYER
  if fell && rules.actors[game.PLAYER].health > 0 || rules.exhibit != .None {
    cinema^ = {}
    return
  }
  skipped := input.pointer.clicked || input.pressed != {}
  if skipped && cinema.age > SKIP_AFTER && pause.age < pause.still + pause.slow {
    pause.age = pause.still + pause.slow
  }
  stays := fell || pause.age < pause.still + pause.slow + pause.ease / 2
  if cinema.age > pause.still {
    step := 1 / f32(MOVE_IN_SECONDS) if stays else -1 / f32(MOVE_OUT_SECONDS)
    cinema.moved = clamp(cinema.moved + step * input.seconds, 0, 1)
  }
  t := cinema.moved
  cinema.blend = t * t * t * (t * (6 * t - 15) + 10)
  if !stays && cinema.moved <= 0 {
    cinema^ = {}
  }
}

@(private)
cinema_ahead :: proc(cinema: ^Cinema, rules: ^game.State, part: f32, id: game.Actor_Id) -> f32 {
  if !cinema.on || id not_in game.FIGHTERS || rules.actors[id].activity not_in SMOOTH_CLIPS {
    return 0
  }
  rate := shared.RATES[rules.rate]
  ticks := shared.TICKS_PER_SECOND / rate
  since := f32(rules.tick % u64(ticks)) + part
  return since / f32(ticks) * f32(game.UNITS_PER_SECOND / rate)
}

@(private)
cinema_eye :: proc(cinema: ^Cinema, rules: ^game.State, part: f32, eye: ^Eye) {
  if cinema.blend <= 0 || eye.bent {
    return
  }
  blend := cinema.blend
  ahead := cinema_ahead(cinema, rules, part, cinema.who)
  actor := &rules.actors[cinema.who]
  fallen: f32
  #partial switch actor.activity {
  case .Fall:
    fallen = math.smoothstep(f32(0), 1, (f32(actor.units) + ahead) / game.FALL_UNITS)
  case .Down:
    fallen = 1
  }
  cinema.at = person_place(rules, cinema.who, ahead)
  cinema.height = math.lerp(f32(STANDING_MIDDLE), LYING_MIDDLE, fallen)
  yaw := cinema.yaw + math.sign(cinema.yaw) * SWING_CREEP * cinema.age
  way := yaw - eye.turn.yaw
  way -= math.round(way / math.TAU) * math.TAU
  eye.turn = {
    yaw  = eye.turn.yaw + way * blend,
    tilt = math.lerp(eye.turn.tilt, TILT, blend),
    zoom = math.lerp(eye.turn.zoom, ZOOM + ZOOM_CREEP * cinema.age, blend),
  }
  _, _, forward := shared.turn_axes(eye.turn)
  seen := cinema.at + forward.xz * (cinema.height / -forward.y)
  eye.center = linalg.lerp(eye.center, seen, blend)
}

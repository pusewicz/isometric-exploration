package game

import "../shared"

UNITS_PER_SECOND :: 30
UNITS_PER_HEX :: 12
WALK_UNITS :: 2 * UNITS_PER_HEX
FIDGET_UNITS :: 72
USE_UNITS :: 42
USE_ACTION :: 21
SHOOT_UNITS :: 36
SHOOT_ACTION :: 18
RELOAD_UNITS :: 48
HURT_UNITS :: 18
FALL_UNITS :: 36
POSE_UNITS :: 3

Actor_Id :: enum u8 {
  Drifter,
  Tinker,
  Keeper,
  Raider,
  Cat,
}

PLAYER :: Actor_Id.Drifter

Activity :: enum u8 {
  Stand,
  Fidget,
  Walk,
  Use,
  Shoot,
  Reload,
  Hurt,
  Fall,
  Down,
  Away,
  Sleep,
  Play,
  Love,
}

Actor :: struct {
  hex:      Hex,
  facing:   Direction,
  activity: Activity,
  units:    int,
  stride:   int,
  path:     Path,
  at:       int,
  goal:     Maybe(Hex),
  spot:     Maybe(Spot_Kind),
  pets:     bool,
  wait:     int,
  health:   int,
  shells:   int,
}

actor_next :: proc(actor: ^Actor) -> Hex {
  return hex_next(actor.hex, actor.facing) if actor.activity == .Walk else actor.hex
}

actor_place :: proc(actor: ^Actor) -> [2]f32 {
  place := hex_place(actor.hex)
  if actor.activity == .Walk {
    place += direction_step(actor.facing) * f32(actor.units) / UNITS_PER_HEX
  }
  return place
}

actor_way :: proc(
  state: ^State,
  id: Actor_Id,
  wanted: Hex,
  spot: Maybe(Spot_Kind),
  path: ^Path,
) -> (
  goal: Hex,
  ok: bool,
) {
  from := actor_next(&state.actors[id])
  goal = path_goal(state, from, wanted, id) or_return
  if spot != nil && goal != wanted {
    return goal, false
  }
  return goal, path_find(state, from, goal, id, path)
}

actor_send :: proc(
  state: ^State,
  id: Actor_Id,
  wanted: Hex,
  spot: Maybe(Spot_Kind),
  pets := false,
) -> bool {
  actor := &state.actors[id]
  path: Path
  goal := actor_way(state, id, wanted, spot, &path) or_return
  actor.goal = goal
  actor.spot = spot
  actor.pets = pets
  if actor.activity == .Walk {
    return true
  }
  actor.path = path
  actor.at = 0
  set_activity(actor, .Walk)
  if !walk_on(state, id) {
    walk_end(state, id)
  }
  return true
}

actor_step :: proc(state: ^State, id: Actor_Id, units: int) {
  actor := &state.actors[id]
  switch actor.activity {
  case .Stand, .Down, .Away:
  case .Sleep, .Play, .Love:
    actor.units = (actor.units + units) % FIDGET_UNITS
  case .Fidget:
    activity_step(actor, units, FIDGET_UNITS, .Stand)
  case .Hurt:
    activity_step(actor, units, HURT_UNITS, .Stand)
  case .Fall:
    activity_step(actor, units, FALL_UNITS, .Down)
  case .Reload:
    if activity_step(actor, units, RELOAD_UNITS, .Stand) {
      reload_end(state, id)
    }
  case .Shoot:
    before := actor.units
    activity_step(actor, units, SHOOT_UNITS, .Stand)
    if before < SHOOT_ACTION && before + units >= SHOOT_ACTION {
      shot_land(state, id)
    }
  case .Use:
    before := actor.units
    actor.units += units
    if before < USE_ACTION && actor.units >= USE_ACTION {
      if spot, ok := actor.spot.?; ok {
        spot_use(state, spot)
      } else if actor.pets {
        cat_pet(state)
      }
    }
    if actor.units >= USE_UNITS {
      actor.spot = nil
      actor.pets = false
      set_activity(actor, .Stand)
    }
  case .Walk:
    actor.units += units
    actor.stride = (actor.stride + units) % WALK_UNITS
    if actor.units >= UNITS_PER_HEX {
      actor.units -= UNITS_PER_HEX
      actor.hex = hex_next(actor.hex, actor.facing)
      if !walk_on(state, id) {
        walk_end(state, id)
      }
    }
  }
}

@(private = "file")
activity_step :: proc(actor: ^Actor, units, length: int, next: Activity) -> bool {
  actor.units += units
  if actor.units < length {
    return false
  }
  set_activity(actor, next)
  return true
}

@(private)
actor_stop :: proc(actor: ^Actor) {
  if actor.activity == .Walk {
    actor.goal = actor_next(actor)
    actor.spot = nil
    actor.pets = false
    clear(&actor.path)
    actor.at = 0
  }
}

@(private)
actor_halt :: proc(actor: ^Actor, activity: Activity) {
  actor.goal = nil
  actor.spot = nil
  actor.pets = false
  clear(&actor.path)
  actor.at = 0
  set_activity(actor, activity)
}

@(private)
set_activity :: proc(actor: ^Actor, activity: Activity) {
  actor.activity = activity
  actor.units = 0
  actor.stride = 0
}

@(private = "file")
walk_on :: proc(state: ^State, id: Actor_Id) -> bool {
  actor := &state.actors[id]
  goal := actor.goal.? or_return
  end := actor.hex
  for direction in actor.path[actor.at:] {
    end = hex_next(end, direction)
  }
  if end != goal || is_way_blocked(state, id) {
    path: Path
    if !path_find(state, actor.hex, goal, id, &path) {
      actor.spot = nil
      return false
    }
    actor.path = path
    actor.at = 0
  }
  if actor.at == len(actor.path) {
    return false
  }
  if !fight_pay_step(state, id) {
    return false
  }
  actor.facing = actor.path[actor.at]
  actor.at += 1
  return true
}

@(private = "file")
is_way_blocked :: proc(state: ^State, id: Actor_Id) -> bool {
  actor := &state.actors[id]
  if actor.at == len(actor.path) {
    return false
  }
  return is_occupied(state, hex_next(actor.hex, actor.path[actor.at]), id)
}

@(private = "file")
walk_end :: proc(state: ^State, id: Actor_Id) {
  actor := &state.actors[id]
  actor.goal = nil
  if spot, ok := actor.spot.?; ok {
    actor.facing = LEVEL_SPOTS[spot].facing
    set_activity(actor, .Use)
  } else if cat := state.actors[.Cat].hex;
     actor.pets && hex_distance(actor.hex, cat) <= CAT_REACH {
    actor.facing = direction_towards(actor.hex, cat)
    set_activity(actor, .Use)
  } else {
    actor.pets = false
    set_activity(actor, .Stand)
  }
}

pose_index :: proc(actor: ^Actor) -> int {
  switch actor.activity {
  case .Stand, .Away:
    return 0
  case .Down:
    return FALL_UNITS / POSE_UNITS - 1
  case .Walk:
    return actor.stride
  case .Fidget, .Use, .Shoot, .Reload, .Hurt, .Fall, .Sleep, .Play, .Love:
    return actor.units / POSE_UNITS
  }
  return 0
}

#assert(UNITS_PER_SECOND % 15 == 0 && shared.TICKS_PER_SECOND % UNITS_PER_SECOND == 0)

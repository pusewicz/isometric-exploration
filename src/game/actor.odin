package game

import "../protocol"
import "../shared"

UNITS_PER_SECOND :: 30
UNITS_PER_HEX :: 12
WALK_UNITS :: 2 * UNITS_PER_HEX
RUN_PACE :: 2
FIDGET_UNITS :: 72
USE_UNITS :: 42
USE_ACTION :: 21
SHOOT_UNITS :: 36
SHOOT_ACTION :: 18
RELOAD_UNITS :: 48
HURT_UNITS :: 18
FALL_UNITS :: 36
POSE_UNITS :: 3

Actor_Id :: enum u16 {
  Drifter,
  Tinker,
  Keeper,
  Raider,
  Cat,
  Peddler,
  Cart,
  Beggar,
  Sounder,
  Doorman,
}

Character :: shared.Character

PLAYER :: Actor_Id.Drifter
FIRST_GUEST :: Actor_Id(len(Actor_Id))
ACTORS :: len(Actor_Id) + protocol.MAX_PLAYERS

#assert(ACTORS <= protocol.MAX_ACTORS)
#assert(PATH_LIMIT <= int(max(u8)))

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
  Run,
  Work,
  Talk,
}

MOVING :: bit_set[Activity;u16]{.Walk, .Run}

Actor :: struct {
  hex:       Hex,
  end:       Hex,
  goal:      Maybe(Hex),
  facing:    Direction,
  activity:  Activity,
  units:     i16,
  stride:    i16,
  at:        u8,
  steps:     u8,
  spot:      Maybe(Spot_Kind),
  pets:      bool,
  talks:     Maybe(Actor_Id),
  character: Character,
  wait:      int,
  health:    int,
  shells:    int,
}

is_guest :: proc(id: Actor_Id) -> bool {
  return id >= FIRST_GUEST
}

guest_at :: proc(state: ^State, id: Actor_Id) -> ^Actor {
  return &state.guests[int(id) - len(Actor_Id)]
}

guest_name :: proc(state: ^State, id: Actor_Id) -> ^protocol.Name {
  return &state.names[int(id) - len(Actor_Id)]
}

actor_at :: proc(state: ^State, id: Actor_Id) -> ^Actor {
  return guest_at(state, id) if is_guest(id) else &state.actors[id]
}

actor_count :: proc(state: ^State) -> int {
  return len(Actor_Id) + state.guest_slots
}

actor_next :: proc(actor: ^Actor) -> Hex {
  return hex_next(actor.hex, actor.facing) if actor.activity in MOVING else actor.hex
}

actor_place :: proc(actor: ^Actor) -> [2]f32 {
  place := hex_place(actor.hex)
  if actor.activity in MOVING {
    place += direction_step(actor.facing) * f32(actor.units) / UNITS_PER_HEX
  }
  return place
}

activity_pace :: proc(activity: Activity) -> int {
  return RUN_PACE if activity == .Run else 1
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
  others := board_others(state, id)
  return way_to(state, &others, actor_next(actor_at(state, id)), wanted, spot, path)
}

@(private = "file")
way_to :: proc(
  state: ^State,
  others: ^Board,
  from, wanted: Hex,
  spot: Maybe(Spot_Kind),
  path: ^Path,
) -> (
  goal: Hex,
  ok: bool,
) {
  goal = path_goal(&state.open, others, from, wanted) or_return
  if spot != nil && goal != wanted {
    return goal, false
  }
  return goal, path_search(&state.open, others, from, goal, path)
}

actor_send :: proc(
  state: ^State,
  id: Actor_Id,
  wanted: Hex,
  spot: Maybe(Spot_Kind),
  pets := false,
  runs := false,
  talks: Maybe(Actor_Id) = nil,
) -> bool {
  actor := actor_at(state, id)
  others := board_others(state, id)
  path: Path
  goal := way_to(state, &others, actor_next(actor), wanted, spot, &path) or_return
  actor.goal = goal
  actor.spot = spot
  actor.pets = pets
  actor.talks = talks
  was_moving := actor.activity in MOVING
  set_activity(actor, .Run if runs else .Walk)
  if was_moving {
    return true
  }
  way_keep(state, id, &path, goal)
  if !walk_on(state, id, &others) {
    walk_end(state, id)
  }
  return true
}

@(private = "file")
way_keep :: proc(state: ^State, id: Actor_Id, path: ^Path, goal: Hex) {
  actor := actor_at(state, id)
  state.ways[int(id)] = way_pack(path)
  actor.at = 0
  actor.steps = u8(len(path))
  actor.end = goal
}

people_walk :: proc(state: ^State, units: int) {
  board := board_people(state)
  for index in 0 ..< actor_count(state) {
    id := Actor_Id(index)
    actor := actor_at(state, id)
    if id == .Cart {
      continue
    }
    left := actor.hex
    board_remove_actor(&board, actor)
    if id == .Peddler {
      board_add_actor(&board, &state.actors[.Cart])
    }
    actor_step(state, id, units, &board)
    if id == .Peddler {
      board_remove_actor(&board, &state.actors[.Cart])
      cart_follow(state, left)
      board_add_actor(&board, &state.actors[.Cart])
    }
    board_add_actor(&board, actor)
  }
}

@(private = "file")
actor_step :: proc(state: ^State, id: Actor_Id, units: int, others: ^Board) {
  actor := actor_at(state, id)
  switch actor.activity {
  case .Stand, .Down, .Away:
  case .Sleep, .Play, .Love, .Talk:
    actor.units = (actor.units + i16(units)) % FIDGET_UNITS
  case .Fidget, .Work:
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
    before := int(actor.units)
    activity_step(actor, units, SHOOT_UNITS, .Stand)
    if before < SHOOT_ACTION && before + units >= SHOOT_ACTION {
      shot_land(state, id)
    }
  case .Use:
    before := int(actor.units)
    actor.units += i16(units)
    if before < USE_ACTION && actor.units >= USE_ACTION {
      if spot, ok := actor.spot.?; ok {
        spot_use(state, spot)
      } else if actor.pets {
        cat_pet(state, id)
      }
    }
    if actor.units >= USE_UNITS {
      actor.spot = nil
      actor.pets = false
      set_activity(actor, .Stand)
    }
  case .Walk, .Run:
    actor.units += i16(units * activity_pace(actor.activity))
    actor.stride = (actor.stride + i16(units)) % WALK_UNITS
    if actor.units >= UNITS_PER_HEX {
      actor.units -= UNITS_PER_HEX
      actor.hex = hex_next(actor.hex, actor.facing)
      if !walk_on(state, id, others) {
        walk_end(state, id)
      }
    }
  }
}

@(private = "file")
activity_step :: proc(actor: ^Actor, units, length: int, next: Activity) -> bool {
  actor.units += i16(units)
  if int(actor.units) < length {
    return false
  }
  set_activity(actor, next)
  return true
}

@(private)
actor_stop :: proc(actor: ^Actor) {
  if actor.activity in MOVING {
    actor.goal = actor_next(actor)
    actor.spot = nil
    actor.pets = false
    actor.talks = nil
    actor.at = 0
    actor.steps = 0
  }
}

@(private)
actor_halt :: proc(actor: ^Actor, activity: Activity) {
  actor.goal = nil
  actor.spot = nil
  actor.pets = false
  actor.talks = nil
  actor.at = 0
  actor.steps = 0
  set_activity(actor, activity)
}

@(private)
set_activity :: proc(actor: ^Actor, activity: Activity) {
  keeps_step := actor.activity in MOVING && activity in MOVING
  actor.activity = activity
  if keeps_step {
    return
  }
  actor.units = 0
  actor.stride = 0
}

@(private = "file")
walk_on :: proc(state: ^State, id: Actor_Id, others: ^Board) -> bool {
  actor := actor_at(state, id)
  goal := actor.goal.? or_return
  way := &state.ways[int(id)]
  end := actor.end if actor.at < actor.steps else actor.hex
  blocked :=
    actor.at < actor.steps && board_has(others, hex_next(actor.hex, way_step(way, int(actor.at))))
  if end != goal || blocked {
    path: Path
    if !path_search(&state.open, others, actor.hex, goal, &path) {
      actor.spot = nil
      return false
    }
    way_keep(state, id, &path, goal)
  }
  if actor.at == actor.steps {
    return false
  }
  if !fight_pay_step(state, id) {
    return false
  }
  actor.facing = way_step(way, int(actor.at))
  actor.at += 1
  return true
}

@(private = "file")
walk_end :: proc(state: ^State, id: Actor_Id) {
  actor := actor_at(state, id)
  actor.goal = nil
  if friend, talks := actor.talks.?; talks {
    if stranger_is_in_reach(state, actor, friend) {
      actor.facing = direction_towards(actor.hex, state.actors[friend].hex)
    } else {
      actor.talks = nil
    }
    set_activity(actor, .Stand)
  } else if spot, ok := actor.spot.?; ok {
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
  case .Walk, .Run:
    return int(actor.stride)
  case .Fidget, .Use, .Shoot, .Reload, .Hurt, .Fall, .Sleep, .Play, .Love, .Work, .Talk:
    return int(actor.units) / POSE_UNITS
  }
  return 0
}

#assert(UNITS_PER_SECOND / 5 * RUN_PACE <= UNITS_PER_HEX)
#assert(UNITS_PER_SECOND % 15 == 0 && shared.TICKS_PER_SECOND % UNITS_PER_SECOND == 0)

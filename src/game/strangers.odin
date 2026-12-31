package game

import "../shared"

@(private = "file")
RANDOM_SALT :: 0x2c1b3c6d
TALK_REACH :: 2
MEETING_TICKS :: 75 * shared.TICKS_PER_SECOND
MEET_AT :: 32 * shared.TICKS_PER_SECOND
MEET_LINES :: 3
MEET_LINE_TICKS :: 7 * shared.TICKS_PER_SECOND / 2
MEET_END :: MEET_AT + MEET_LINES * MEET_LINE_TICKS
@(private = "file")
MEETING_STEP :: 3
@(private = "file")
HELD_LIMIT_TICKS :: 120 * shared.TICKS_PER_SECOND
@(private = "file")
LEAVES_HOUR :: 21
@(private = "file")
COMES_HOUR :: 6
@(private = "file")
UNSEEN_DISTANCE :: 22
@(private = "file")
STAYS_CHANCE :: 60
@(private = "file")
WORKS_CHANCE :: 65

#assert(MEET_END < MEETING_TICKS)
#assert(len(Meeting) % MEETING_STEP != 0)

STRANGERS :: bit_set[Actor_Id;u16]{.Peddler, .Beggar, .Sounder, .Doorman}

Strangers :: struct {
  random: Random,
  held:   [Actor_Id]int,
}

Meeting :: enum u8 {
  Price,
  Leak,
  Threshold,
  Float,
  House,
  Offer,
  Late,
}

Pair :: struct {
  caller: Actor_Id,
  host:   Actor_Id,
}

@(rodata)
MEETINGS := [Meeting]Pair {
  .Price     = {.Peddler, .Beggar},
  .Leak      = {.Sounder, .Peddler},
  .Threshold = {.Doorman, .Beggar},
  .Float     = {.Sounder, .Doorman},
  .House     = {.Beggar, .Doorman},
  .Offer     = {.Peddler, .Doorman},
  .Late      = {.Beggar, .Sounder},
}

STRANGER_POSTS :: 4

@(rodata)
POSTS := #partial [Actor_Id][STRANGER_POSTS]Hex {
  .Peddler = {{27, 58}, {21, 55}, {33, 57}, {24, 48}},
  .Beggar  = {{29, 52}, {27, 60}, {19, 52}, {25, 46}},
  .Sounder = {{28, 45}, {16, 58}, {30, 60}, {38, 61}},
  .Doorman = {{20, 53}, {31, 58}, {27, 44}, {23, 60}},
}

ROAD_END :: Hex{55, 45}

@(private)
strangers_init :: proc(state: ^State) {
  state.strangers.random.state = state.seed ~ RANDOM_SALT
  for id in STRANGERS {
    actor := &state.actors[id]
    actor.hex = POSTS[id][0]
    actor.facing = .South_East
    actor.wait = random_seconds(state, 1, 6)
    if state.pinned {
      set_activity(actor, .Away)
    }
  }
  cart_place(state)
}

@(private = "file")
cart_place :: proc(state: ^State) {
  peddler, cart := &state.actors[.Peddler], &state.actors[.Cart]
  set_activity(cart, .Away if peddler.activity == .Away else .Stand)
  for direction in ([?]Direction{.West, .North_West, .South_West, .East, .North_East, .South_East}) {
    hex := hex_next(peddler.hex, direction)
    if level_is_open(hex) && !is_occupied(state, hex, .Cart) {
      cart.hex = hex
      cart.facing = direction_towards(hex, peddler.hex)
      return
    }
  }
}

@(private)
cart_follow :: proc(state: ^State, left: Hex) {
  peddler, cart := &state.actors[.Peddler], &state.actors[.Cart]
  if peddler.activity in OUT_OF_PLAY {
    return
  }
  if peddler.hex != left {
    cart.hex = left
  }
  cart.facing = direction_towards(cart.hex, peddler.hex)
  set_activity(cart, .Walk if peddler.activity in MOVING else .Stand)
  if cart.activity == .Walk {
    cart.units = peddler.units
    cart.stride = peddler.stride
  }
}

stranger_at :: proc(state: ^State, hex: Hex) -> (id: Actor_Id, ok: bool) {
  for one in STRANGERS + {.Cart} {
    actor := &state.actors[one]
    if actor.activity != .Away && (actor.hex == hex || actor_next(actor) == hex) {
      return .Peddler if one == .Cart else one, true
    }
  }
  return {}, false
}

@(private)
stranger_wanted :: proc(state: ^State, hex: Hex) -> Maybe(Actor_Id) {
  id, ok := stranger_at(state, hex)
  return id if ok else nil
}

@(private)
stranger_is_in_reach :: proc(state: ^State, actor: ^Actor, id: Actor_Id) -> bool {
  stranger := &state.actors[id]
  return stranger.activity != .Away && hex_distance(actor.hex, stranger.hex) <= TALK_REACH
}

meeting_at :: proc(tick: u64) -> (meeting: Meeting, age: int) {
  turn := int(tick / MEETING_TICKS % len(Meeting))
  return Meeting(turn * MEETING_STEP % len(Meeting)), int(tick % MEETING_TICKS)
}

meeting_line :: proc(state: ^State) -> (meeting: Meeting, line: int, speaker: Actor_Id, ok: bool) {
  age: int
  meeting, age = meeting_at(state.tick)
  if age < MEET_AT || age >= MEET_END {
    return meeting, 0, {}, false
  }
  pair := MEETINGS[meeting]
  caller, host := &state.actors[pair.caller], &state.actors[pair.host]
  if caller.activity != .Talk || host.activity != .Talk {
    return meeting, 0, {}, false
  }
  line = (age - MEET_AT) / MEET_LINE_TICKS
  speaker = pair.caller if line % 2 == 0 else pair.host
  return meeting, line, speaker, hex_distance(caller.hex, host.hex) <= TALK_REACH
}

@(private)
strangers_hush :: proc(state: ^State) {
  for id in STRANGERS {
    actor := &state.actors[id]
    if actor.activity == .Talk || actor.activity == .Sleep {
      actor_halt(actor, .Stand)
    }
    state.strangers.held[id] = 0
  }
  for index in 0 ..< actor_count(state) {
    actor_at(state, Actor_Id(index)).talks = nil
  }
}

@(private)
strangers_step :: proc(state: ^State) {
  if state.pinned {
    return
  }
  held: bit_set[Actor_Id;u16]
  for id in STRANGERS {
    if state.actors[id].activity != .Away && listens(state, id) {
      held += {id}
    }
  }
  meeting, age := meeting_at(state.tick)
  pair := MEETINGS[meeting]
  meets := age < MEET_END && is_free(state, pair.caller, held) && is_free(state, pair.host, held)
  for id in STRANGERS - held {
    actor := &state.actors[id]
    if id == .Peddler && peddler_travels(state) {
      continue
    }
    if meets && (id == pair.caller || id == pair.host) {
      meet(state, id, pair.host if id == pair.caller else pair.caller, id == pair.caller, age)
      continue
    }
    if actor.activity == .Talk {
      actor_halt(actor, .Stand)
      actor.wait = random_seconds(state, 1, 4)
    }
    stroll(state, id)
  }
}

@(private = "file")
listens :: proc(state: ^State, id: Actor_Id) -> bool {
  stranger := &state.actors[id]
  coming := false
  near: ^Actor
  for index in 0 ..< actor_count(state) {
    actor := actor_at(state, Actor_Id(index))
    if friend, ok := actor.talks.?; !ok || friend != id {
      continue
    }
    if actor.activity in MOVING {
      coming = true
    } else if stranger_is_in_reach(state, actor, id) {
      near = actor
    } else {
      actor.talks = nil
    }
  }
  if near == nil {
    state.strangers.held[id] = 0
    if coming {
      actor_stop(stranger)
    }
    return coming
  }
  state.strangers.held[id] += 1
  if state.online.role == .Server && state.strangers.held[id] > HELD_LIMIT_TICKS {
    for index in 0 ..< actor_count(state) {
      actor := actor_at(state, Actor_Id(index))
      if friend, ok := actor.talks.?; ok && friend == id {
        actor.talks = nil
      }
    }
    return false
  }
  talk_with(stranger, near.hex)
  return true
}

@(private = "file")
talk_with :: proc(actor: ^Actor, hex: Hex) {
  if actor.activity in MOVING {
    actor_stop(actor)
    return
  }
  if actor.hex != hex {
    actor.facing = direction_towards(actor.hex, hex)
  }
  if actor.activity != .Talk {
    actor_halt(actor, .Talk)
  }
}

@(private = "file")
is_free :: proc(state: ^State, id: Actor_Id, held: bit_set[Actor_Id;u16]) -> bool {
  if id == .Peddler && is_late(state) {
    return false
  }
  activity := state.actors[id].activity
  return id not_in held && activity != .Away && activity != .Sleep
}

@(private = "file")
meet :: proc(state: ^State, id, other: Actor_Id, calls: bool, age: int) {
  actor, friend := &state.actors[id], &state.actors[other]
  together := hex_distance(actor.hex, friend.hex) <= TALK_REACH
  if !calls || together {
    actor_stop(actor)
  } else if actor.activity not_in MOVING {
    actor_send(state, id, friend.hex, nil)
  }
  if together && age >= MEET_AT && friend.activity not_in MOVING {
    talk_with(actor, friend.hex)
  }
}

@(private = "file")
is_late :: proc(state: ^State) -> bool {
  hour := time_of_day(state) / HOUR_TICKS
  return hour >= LEAVES_HOUR || hour < COMES_HOUR
}

@(private = "file")
is_unseen :: proc(state: ^State, hex: Hex) -> bool {
  for index in 0 ..< actor_count(state) {
    id := Actor_Id(index)
    actor := actor_at(state, id)
    if (id == PLAYER || is_guest(id)) &&
       actor.activity != .Away &&
       hex_distance(actor.hex, hex) < UNSEEN_DISTANCE {
      return false
    }
  }
  return true
}

@(private = "file")
peddler_travels :: proc(state: ^State) -> bool {
  peddler := &state.actors[.Peddler]
  if peddler.activity == .Away {
    if is_late(state) || !is_unseen(state, ROAD_END) || is_occupied(state, ROAD_END, .Peddler) {
      return true
    }
    peddler.hex = ROAD_END
    actor_halt(peddler, .Stand)
    peddler.wait = 0
    cart_place(state)
    return true
  }
  if !is_late(state) {
    return false
  }
  if peddler.activity in MOVING {
    return true
  }
  if hex_distance(peddler.hex, ROAD_END) > TALK_REACH {
    actor_send(state, .Peddler, ROAD_END, nil)
  } else if is_unseen(state, ROAD_END) {
    actor_halt(peddler, .Away)
    actor_halt(&state.actors[.Cart], .Away)
  } else if peddler.activity == .Talk {
    actor_halt(peddler, .Stand)
  }
  return true
}

@(private = "file")
stroll :: proc(state: ^State, id: Actor_Id) {
  actor := &state.actors[id]
  if actor.activity != .Stand && actor.activity != .Sleep {
    return
  }
  if actor.wait > 0 {
    actor.wait -= 1
    return
  }
  random := &state.strangers.random
  if id == .Beggar && is_late(state) && actor.hex == POSTS[id][0] {
    if actor.activity != .Sleep {
      actor_halt(actor, .Sleep)
    }
    actor.wait = random_seconds(state, 20, 60)
    return
  }
  if actor.activity == .Sleep {
    actor_halt(actor, .Stand)
  }
  away := true
  for post in POSTS[id] {
    away &&= actor.hex != post
  }
  sleepy := id == .Beggar && is_late(state)
  if !away && !sleepy && random_below(random, 100) < STAYS_CHANCE {
    works := random_below(random, 100) < WORKS_CHANCE
    actor_halt(actor, .Work if works else .Fidget)
    actor.wait = random_seconds(state, 1, 5)
    return
  }
  post := POSTS[id][0 if sleepy else random_below(random, STRANGER_POSTS)]
  if post != actor.hex {
    actor_send(state, id, post, nil)
  }
  actor.wait = random_seconds(state, 1, 5)
}

@(private = "file")
random_seconds :: proc(state: ^State, least, most: int) -> int {
  spread := (most - least) * shared.TICKS_PER_SECOND
  return least * shared.TICKS_PER_SECOND + random_below(&state.strangers.random, spread + 1)
}

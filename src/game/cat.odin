package game

import "../shared"

@(private = "file")
RANDOM_SALT :: 0x1b873593
CAT_LOVE_TICKS :: 3 * shared.TICKS_PER_SECOND
@(private = "file")
CAT_FOLLOW_TICKS :: 45 * shared.TICKS_PER_SECOND
@(private = "file")
CAT_NEAR :: 2
CAT_REACH :: 2
@(private = "file")
CAT_FAR :: 5
@(private = "file")
CAT_ROAM :: 7
@(private = "file")
CAT_TRIES :: 12
@(private = "file")
CAT_PLAYS :: 15

Cat :: struct {
  random:       Random,
  follow_until: u64,
  pets:         int,
  friend:       Actor_Id,
}

@(private)
cat_init :: proc(state: ^State) {
  state.cat.random.state = state.seed ~ RANDOM_SALT
  cat := &state.actors[.Cat]
  if state.pinned {
    set_activity(cat, .Away)
    return
  }
  set_activity(cat, .Sleep)
  cat.wait = 6 * shared.TICKS_PER_SECOND
}

@(private)
cat_pet :: proc(state: ^State, friend: Actor_Id) {
  cat := &state.actors[.Cat]
  if cat.activity == .Walk {
    return
  }
  state.cat.pets += 1
  state.cat.friend = friend
  state.cat.follow_until = state.tick + CAT_FOLLOW_TICKS
  cat.facing = direction_towards(cat.hex, actor_at(state, friend).hex)
  actor_halt(cat, .Love)
  cat.wait = CAT_LOVE_TICKS
}

@(private)
cat_wake :: proc(state: ^State) {
  cat := &state.actors[.Cat]
  if cat.activity != .Walk {
    actor_halt(cat, .Stand)
  }
  state.cat.follow_until = 0
}

cat_is_at :: proc(state: ^State, hex: Hex) -> bool {
  cat := &state.actors[.Cat]
  return cat.activity != .Away && (cat.hex == hex || actor_next(cat) == hex)
}

@(private)
cat_step :: proc(state: ^State) {
  cat, friend := &state.actors[.Cat], actor_at(state, state.cat.friend)
  for index in 0 ..< actor_count(state) {
    if actor_at(state, Actor_Id(index)).pets {
      actor_stop(cat)
      cat.wait = max(cat.wait, shared.TICKS_PER_SECOND)
    }
  }
  if cat.activity == .Away || cat.activity == .Walk {
    return
  }
  if cat.wait > 0 {
    cat.wait -= 1
    return
  }
  if cat.activity == .Stand && random_below(&state.cat.random, 100) < CAT_PLAYS {
    actor_halt(cat, .Play)
    cat.wait = random_seconds(state, 2, 5)
    return
  }
  if state.tick < state.cat.follow_until {
    if hex_distance(cat.hex, friend.hex) > CAT_FAR && actor_send(state, .Cat, friend.hex, nil) {
      cat.wait = shared.TICKS_PER_SECOND
      return
    }
    sit(state, 1, 3)
    return
  }
  if cat.activity != .Sleep && random_below(&state.cat.random, 100) < 55 {
    warm := warm_place(state)
    if hex_distance(cat.hex, warm) <= CAT_NEAR {
      actor_halt(cat, .Sleep)
      cat.wait = random_seconds(state, 14, 30)
      return
    }
    if actor_send(state, .Cat, warm, nil) {
      cat.wait = 1
      return
    }
  }
  if hex, ok := roam_place(state); ok && actor_send(state, .Cat, hex, nil) {
    cat.wait = random_seconds(state, 1, 4)
    return
  }
  sit(state, 2, 6)
}

@(private = "file")
sit :: proc(state: ^State, least, most: int) {
  cat := &state.actors[.Cat]
  if cat.activity != .Stand {
    actor_halt(cat, .Stand)
  }
  cat.wait = random_seconds(state, least, most)
}

@(private = "file")
warm_place :: proc(state: ^State) -> Hex {
  if state.sky.rain > 0 {
    return LEVEL_CAT_SHELTER
  }
  return LEVEL_STARTS[.Cat].hex
}

@(private = "file")
roam_place :: proc(state: ^State) -> (hex: Hex, ok: bool) {
  from := state.actors[.Cat].hex
  for _ in 0 ..< CAT_TRIES {
    hex.column = from.column + i16(random_below(&state.cat.random, 2 * CAT_ROAM + 1)) - CAT_ROAM
    hex.row = from.row + i16(random_below(&state.cat.random, 2 * CAT_ROAM + 1)) - CAT_ROAM
    if hex != from && level_is_open(hex) && !is_occupied(state, hex, .Cat) {
      return hex, true
    }
  }
  return {}, false
}

@(private = "file")
random_seconds :: proc(state: ^State, least, most: int) -> int {
  spread := (most - least) * shared.TICKS_PER_SECOND
  return least * shared.TICKS_PER_SECOND + random_below(&state.cat.random, spread + 1)
}

package game

import "../shared"

FIDGET_JITTER_SECONDS :: 3
FIDGET_SHARE_SECONDS :: 20
FIDGET_LONGEST_SECONDS :: 7
REST_SECONDS :: 9
REST_JITTER_SECONDS :: 14

@(private = "file", rodata)
ERRANDS := [Actor_Id]bit_set[Spot_Kind;u8] {
  .Drifter = {},
  .Tinker  = {.Bench, .Brazier, .Lamp},
  .Keeper  = {.Pump, .Bell, .Brazier},
  .Raider  = {},
  .Cat     = {},
}

fidget_step :: proc(state: ^State) {
  if state.tick < state.fidget_at {
    return
  }
  standing: [dynamic; len(Actor_Id)]Actor_Id
  for &actor, id in state.actors {
    if id != .Cat && actor.activity == .Stand && is_near_camera(state, actor.hex) {
      append(&standing, id)
    }
  }
  seconds := FIDGET_LONGEST_SECONDS
  if len(standing) > 0 {
    chosen := standing[random_below(&state.random, len(standing))]
    set_activity(&state.actors[chosen], .Fidget)
    seconds = clamp(FIDGET_SHARE_SECONDS / len(standing), 1, FIDGET_LONGEST_SECONDS)
  }
  jitter := random_below(&state.random, FIDGET_JITTER_SECONDS * shared.TICKS_PER_SECOND + 1)
  state.fidget_at = state.tick + u64(seconds * shared.TICKS_PER_SECOND + jitter)
}

errand_step :: proc(state: ^State, id: Actor_Id) {
  actor := &state.actors[id]
  if ERRANDS[id] == {} || actor.activity != .Stand {
    return
  }
  if actor.wait > 0 {
    actor.wait -= 1
    return
  }
  rest := REST_SECONDS * shared.TICKS_PER_SECOND
  actor.wait = rest + random_below(&state.random, REST_JITTER_SECONDS * shared.TICKS_PER_SECOND)
  errands := ERRANDS[id]
  for spot, kind in LEVEL_SPOTS {
    if spot.hex == actor.hex {
      errands -= {kind}
    }
  }
  pick := random_below(&state.random, card(errands))
  for spot in errands {
    if pick == 0 {
      actor_send(state, id, LEVEL_SPOTS[spot].hex, spot)
      return
    }
    pick -= 1
  }
}

is_near_camera :: proc(state: ^State, hex: Hex) -> bool {
  offset := hex_place(hex) - state.camera.value
  return abs(offset.x) < VIEW_REACH.x && abs(offset.y) < VIEW_REACH.y
}

@(private)
ask_to_leave :: proc(state: ^State, hex: Hex) {
  for &actor, id in state.actors {
    if id != PLAYER && actor.hex == hex {
      if id == .Cat {
        cat_wake(state)
      }
      actor.wait = 0
    }
  }
}

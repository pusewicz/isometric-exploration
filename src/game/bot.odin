package game

import "../shared"

@(private = "file")
TOUR_WAIT :: 2 * shared.TICKS_PER_SECOND
@(private = "file")
RETRY_TICKS :: 30

@(private = "file", rodata)
TOUR := [?]Maybe(Spot_Kind){.Pump, .Lamp, nil, .Brazier, .Bench}

bot_input :: proc(state: ^State) -> shared.Input {
  waited := state.idle_ticks - TOUR_WAIT
  if bot_finished(state) || waited < 0 || waited % RETRY_TICKS != 0 {
    return {}
  }
  if state.orders >= len(TOUR) {
    return {pressed = {.Mood}}
  }
  if spot, ok := TOUR[state.orders].?; ok {
    return {order = order_of(LEVEL_SPOTS[spot].at)}
  }
  return {order = order_of(LEVEL_BEHIND)}
}

bot_finished :: proc(state: ^State) -> bool {
  if state.exhibit != .None {
    return true
  }
  toured := state.orders >= len(TOUR) && player_is_idle(state)
  return toured && (state.pinned || state.save_revision > 0)
}

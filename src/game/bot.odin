package game

import "core:math"

import "../shared"

@(private = "file")
TOUR_WAIT :: 2 * shared.TICKS_PER_SECOND
@(private = "file")
RETRY_TICKS :: 30

@(private = "file", rodata)
TOUR := [?]Maybe(Spot_Kind){.Pump, .Lamp, nil, .Brazier, .Bench}

@(private = "file")
SHOW_START :: 5 * shared.TICKS_PER_SECOND
@(private = "file")
SHOW_TICKS :: 11 * shared.TICKS_PER_SECOND
@(private = "file", rodata)
SHOW_MOODS := [?]u64{34 * shared.TICKS_PER_SECOND, 56 * shared.TICKS_PER_SECOND}
@(private = "file")
SHOW_LANDING :: 52 * shared.TICKS_PER_SECOND

bot_input :: proc(state: ^State) -> shared.Input {
  input := tour_input(state)
  if state.showing {
    show_camera(state, &input)
  }
  return input
}

@(private = "file")
show_camera :: proc(state: ^State, input: ^shared.Input) {
  switch state.tick {
  case SHOW_START, SHOW_LANDING:
    input.pressed += {.Turn}
  case SHOW_START + SHOW_TICKS, SHOW_START + SHOW_TICKS + 1:
    input.pressed += {.Center}
  }
  for tick in SHOW_MOODS {
    if state.tick == tick {
      input.pressed += {.Mood}
    }
  }
  if state.tick <= SHOW_START || state.tick >= SHOW_START + SHOW_TICKS {
    return
  }
  part := f32(state.tick - SHOW_START) / SHOW_TICKS
  whole := f32(math.TAU / SHOW_TICKS / TURN_SPEED)
  input.turn.x = whole * (1 - math.cos(part * math.TAU))
  input.turn.y = 0.55 * math.sin(part * 2 * math.TAU)
  input.zoom = 0.028 * math.sin(part * 2 * math.TAU)
}

@(private = "file")
tour_input :: proc(state: ^State) -> shared.Input {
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

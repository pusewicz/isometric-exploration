package game

import "core:math"

import "../shared"

@(private = "file")
TOUR_WAIT :: 2 * shared.TICKS_PER_SECOND
@(private = "file")
RETRY_TICKS :: 30

@(private = "file", rodata)
TOUR := [?]Maybe(Spot_Kind){.Pump, .Lamp, nil, .Brazier, .Bench, .Radio}

@(private = "file")
SHOW_START :: 5 * shared.TICKS_PER_SECOND
@(private = "file")
SHOW_TICKS :: 11 * shared.TICKS_PER_SECOND
@(private = "file", rodata)
SHOW_SKIPS := [?][2]u64{{34 * shared.TICKS_PER_SECOND, 6}, {56 * shared.TICKS_PER_SECOND, 4}}
@(private = "file")
SHOW_SKIP_TICKS :: 20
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
  for skip in SHOW_SKIPS {
    since := state.tick - skip[0]
    if state.tick >= skip[0] && since % SHOW_SKIP_TICKS == 0 && since / SHOW_SKIP_TICKS < skip[1] {
      input.pressed += {.Time}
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
  if state.fight.phase != .Quiet {
    return fight_input(state)
  }
  if state.dialog.open {
    return {order = order_of_reply(len(dialog_replies(state)) - 1)}
  }
  waited := state.idle_ticks - TOUR_WAIT
  if bot_finished(state) || waited < 0 || waited % RETRY_TICKS != 0 {
    return {}
  }
  if state.orders >= len(TOUR) {
    if spot, missing := missed_spot(state).?; missing {
      return {order = order_of(LEVEL_SPOTS[spot].at)}
    }
    if misses_cat(state) {
      return {order = order_of(state.actors[.Cat].hex)}
    }
    if misses_talk(state) {
      return {order = order_of(state.actors[.Beggar].hex)}
    }
    return {pressed = {.Time}} if state.save_revision == 0 else {}
  }
  if spot, ok := TOUR[state.orders].?; ok {
    return {order = order_of(LEVEL_SPOTS[spot].at)}
  }
  return {order = order_of(LEVEL_BEHIND)}
}

@(private = "file")
missed_spot :: proc(state: ^State) -> Maybe(Spot_Kind) {
  for stop in TOUR {
    if spot, ok := stop.?; ok && state.uses[spot] == 0 {
      return spot
    }
  }
  return nil
}

@(private = "file")
misses_cat :: proc(state: ^State) -> bool {
  return !state.pinned && state.cat.pets == 0
}

@(private = "file")
misses_talk :: proc(state: ^State) -> bool {
  return !state.pinned && state.dialog.turns == 0
}

@(private = "file")
fight_input :: proc(state: ^State) -> shared.Input {
  if !fight_may_act(state, PLAYER) {
    return {}
  }
  decision := fight_decide(state, PLAYER)
  switch decision.kind {
  case .Walk, .Shoot:
    return {order = order_of(decision.hex)}
  case .Reload:
    return {pressed = {.Reload}}
  case .End_Turn:
    return {pressed = {.End_Turn}}
  }
  return {}
}

bot_finished :: proc(state: ^State) -> bool {
  if state.exhibit != .None {
    return true
  }
  toured := state.orders >= len(TOUR) && player_is_idle(state)
  if state.pinned {
    return toured
  }
  fought := !state.fight.on || (state.fight.wins > 0 && state.fight.phase == .Quiet)
  return(
    toured &&
    fought &&
    missed_spot(state) == nil &&
    !misses_cat(state) &&
    !misses_talk(state) &&
    !state.dialog.open &&
    state.save_revision > 0 \
  )
}

package game

import "../shared"

ALARM_SECONDS :: 13
ALARM_TICKS :: ALARM_SECONDS * shared.TICKS_PER_SECOND

Door :: struct {
  low:  [2]f32,
  high: [2]f32,
  top:  f32,
}

alarm_age :: proc(state: ^State) -> (ticks: int, on: bool) {
  if state.tick >= state.alarm_until {
    return 0, false
  }
  return ALARM_TICKS - int(state.alarm_until - state.tick), true
}

@(private)
alarm_start :: proc(state: ^State) {
  if _, on := alarm_age(state); !on {
    state.alarm_until = state.tick + ALARM_TICKS
  }
}

@(private)
alarm_left :: proc(state: ^State) -> u32 {
  age, on := alarm_age(state)
  return u32(ALARM_TICKS - age) if on else 0
}

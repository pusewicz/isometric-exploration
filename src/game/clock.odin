package game

import "../shared"

HOUR_TICKS :: 60 * shared.TICKS_PER_SECOND
DAY_HOURS :: 24
DAY_TICKS :: DAY_HOURS * HOUR_TICKS
HOUR_MINUTES :: 60
DAY_MINUTES :: DAY_HOURS * HOUR_MINUTES
START_HOUR :: 10

@(rodata)
MOOD_HOURS := [shared.Mood]int {
  .Day     = 13,
  .Dusk    = 19,
  .Night   = 23,
  .Morning = 7,
}

@(private = "file", rodata)
MOOD_STARTS := [shared.Mood]int {
  .Day     = 10,
  .Dusk    = 17,
  .Night   = 21,
  .Morning = 5,
}

time_of_day :: proc(state: ^State) -> int {
  passed := 0 if state.pinned else int(state.tick % DAY_TICKS)
  return (state.day_start + passed) % DAY_TICKS
}

time_mood :: proc(state: ^State) -> shared.Mood {
  return mood_at(time_of_day(state))
}

mood_at :: proc(time: int) -> shared.Mood {
  hour := time / HOUR_TICKS
  for mood in ([?]shared.Mood{.Night, .Dusk, .Day, .Morning}) {
    if hour >= MOOD_STARTS[mood] {
      return mood
    }
  }
  return .Night
}

time_set :: proc(state: ^State, time: int) {
  passed := 0 if state.pinned else int(state.tick % DAY_TICKS)
  state.day_start = (time % DAY_TICKS + DAY_TICKS - passed) % DAY_TICKS
}

@(private)
time_skip :: proc(state: ^State) {
  time_set(state, time_of_day(state) + HOUR_TICKS)
  save_change(state)
}

@(private)
time_choose :: proc(state: ^State, minute: int) {
  hour := time_of_day(state) / HOUR_TICKS
  time_set(state, minute * HOUR_TICKS / HOUR_MINUTES)
  if time_of_day(state) / HOUR_TICKS != hour {
    save_change(state)
  }
}

@(private)
time_step :: proc(state: ^State) {
  if !state.pinned && time_of_day(state) % HOUR_TICKS == 0 {
    save_change(state)
  }
}

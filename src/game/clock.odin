package game

import "../shared"

HOUR_TICKS :: 60 * shared.TICKS_PER_SECOND
DAY_HOURS :: 24
DAY_TICKS :: DAY_HOURS * HOUR_TICKS
HOUR_MINUTES :: 60
DAY_MINUTES :: DAY_HOURS * HOUR_MINUTES
START_HOUR :: 10
TIME_LIMIT :: 40_000 * DAY_TICKS

@(rodata)
MOOD_HOURS := [shared.Mood]int {
  .Day     = 13,
  .Dusk    = 19,
  .Night   = 23,
  .Morning = 7,
}

@(private = "file")
DAY_HEIGHT :: 0.42
@(private = "file")
NIGHT_HEIGHT :: -0.10

moment_now :: proc(state: ^State) -> int {
  passed := 0 if state.pinned else int(state.tick)
  return state.day_start + passed
}

@(private)
moment_set :: proc(state: ^State, moment: int) {
  passed := 0 if state.pinned else int(state.tick)
  state.day_start = moment - passed
}

time_of_day :: proc(state: ^State) -> int {
  return moment_now(state) % DAY_TICKS
}

time_mood :: proc(state: ^State) -> shared.Mood {
  return mood_at(sky_time(state))
}

mood_at :: proc(at: Sky_Time) -> shared.Mood {
  height := sun_way(at).y
  if height > DAY_HEIGHT {
    return .Day
  }
  if height < NIGHT_HEIGHT {
    return .Night
  }
  return .Morning if at.time < MOOD_HOURS[.Day] * HOUR_TICKS else .Dusk
}

time_set :: proc(state: ^State, time: int) {
  day := moment_now(state) / DAY_TICKS
  moment_set(state, day * DAY_TICKS + time % DAY_TICKS)
}

@(private)
time_skip :: proc(state: ^State) {
  moment_set(state, moment_now(state) + HOUR_TICKS)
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
day_choose :: proc(state: ^State, day: int) {
  if day != day_now(state) {
    moment_set(state, day * DAY_TICKS + time_of_day(state))
    save_change(state)
  }
}

@(private)
time_step :: proc(state: ^State) {
  if !state.pinned && time_of_day(state) % HOUR_TICKS == 0 {
    save_change(state)
  }
}

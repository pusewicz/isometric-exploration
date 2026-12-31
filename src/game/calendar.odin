package game

import "core:math"

import "../shared"

START_YEAR :: 1998
START_UNIX_SECONDS :: 902_275_200
@(private = "file")
DATE_SLACK_SECONDS :: 30
@(private = "file")
START_YEAR_DAY :: 216
YEAR_DAYS :: 365
MONTHS :: 12

@(private = "file")
YEAR_TICKS :: 31_556_952
@(private = "file")
SPRING_TICKS :: (START_YEAR_DAY - 79) * DAY_TICKS
MONTH_TICKS :: 2_551_443
@(private = "file")
NEW_MOON_TICKS :: 1_015_134

@(private = "file")
LATITUDE :: 38 * math.RAD_PER_DEG
@(private = "file")
AXIS_LEAN :: 23.44 * math.RAD_PER_DEG
@(private = "file")
NOON :: 13 * HOUR_TICKS

Date :: struct {
  year:  int,
  month: int,
  day:   int,
}

@(private = "file", rodata)
MONTH_DAYS := [MONTHS]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}

Sky_Time :: struct {
  time: int,
  date: int,
}

sky_time :: proc(state: ^State) -> Sky_Time {
  return {time_of_day(state), date_now(state)}
}

sky_time_at :: proc(moment: int) -> Sky_Time {
  return {moment % DAY_TICKS, moment}
}

date_now :: proc(state: ^State) -> int {
  if state.online.role == .Alone {
    return moment_now(state)
  }
  return state.date_start + int(state.tick) / shared.TICKS_PER_SECOND
}

date_follow :: proc(state: ^State, date: int) {
  if abs(date - date_now(state)) > DATE_SLACK_SECONDS {
    state.date_start = date - int(state.tick) / shared.TICKS_PER_SECOND
  }
}

day_now :: proc(state: ^State) -> int {
  return date_now(state) / DAY_TICKS
}

date_at :: proc(day: int) -> Date {
  year, left := START_YEAR, START_YEAR_DAY + day
  for left >= year_days(year) {
    left -= year_days(year)
    year += 1
  }
  for days, index in MONTH_DAYS {
    length := days + (1 if index == 1 && year_days(year) > YEAR_DAYS else 0)
    if left < length {
      return {year, index + 1, left + 1}
    }
    left -= length
  }
  return {year, MONTHS, 31}
}

@(private = "file")
year_days :: proc(year: int) -> int {
  leaps := year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  return YEAR_DAYS + 1 if leaps else YEAR_DAYS
}

moon_age :: proc(date: int) -> f32 {
  return f32((date + NEW_MOON_TICKS) % MONTH_TICKS) / MONTH_TICKS
}

moon_fullness :: proc(date: int) -> f32 {
  return (1 - math.cos(moon_age(date) * math.TAU)) / 2
}

sun_way :: proc(at: Sky_Time) -> [3]f32 {
  return way_of(at, year_angle(at.date))
}

moon_way :: proc(at: Sky_Time) -> [3]f32 {
  return way_of(at, year_angle(at.date) + moon_age(at.date) * math.TAU)
}

@(private = "file")
year_angle :: proc(date: int) -> f32 {
  return f32((date + SPRING_TICKS) % YEAR_TICKS) / YEAR_TICKS * math.TAU
}

@(private = "file")
way_of :: proc(at: Sky_Time, angle: f32) -> [3]f32 {
  hours := f32(at.time - NOON) / DAY_TICKS * math.TAU
  turn := hours + year_angle(at.date)
  along, across := math.cos(angle), math.sin(angle) * math.cos(f32(AXIS_LEAN))
  north := math.sin(angle) * math.sin(f32(AXIS_LEAN))
  meridian := along * math.cos(turn) + across * math.sin(turn)
  west := along * math.sin(turn) - across * math.cos(turn)
  sine, cosine := math.sin(f32(LATITUDE)), math.cos(f32(LATITUDE))
  return {-west, sine * north + cosine * meridian, sine * meridian - cosine * north}
}

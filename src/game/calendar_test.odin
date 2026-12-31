#+build !js
#+build !freestanding
package game

import "core:math"
import "core:math/linalg"
import "core:testing"

@(private = "file")
highest :: proc(day: int, way: proc(at: Sky_Time) -> [3]f32) -> (hour: f32, height: f32) {
  height = -1
  for minute in 0 ..< DAY_MINUTES {
    here := way(sky_time_at(day * DAY_TICKS + minute * HOUR_TICKS / HOUR_MINUTES)).y
    if here > height {
      hour, height = f32(minute) / HOUR_MINUTES, here
    }
  }
  return hour, height
}

@(test)
the_calendar_knows_months_and_leap_years :: proc(t: ^testing.T) {
  testing.expect_value(t, date_at(0), Date{1998, 8, 5})
  testing.expect_value(t, date_at(26), Date{1998, 8, 31})
  testing.expect_value(t, date_at(27), Date{1998, 9, 1})
  testing.expect_value(t, date_at(148), Date{1998, 12, 31})
  testing.expect_value(t, date_at(149), Date{1999, 1, 1})
  testing.expect_value(t, date_at(573), Date{2000, 2, 29})
  testing.expect_value(t, date_at(574), Date{2000, 3, 1})
}

@(test)
the_moon_is_full_and_new_on_the_real_days :: proc(t: ^testing.T) {
  HOURS_OFF :: 15
  FULL :: [?]int{3 * 24 + 3, 32 * 24 + 12, 61 * 24 + 21}
  for hour in FULL {
    away := abs(moon_age(hour * HOUR_TICKS) - 0.5) * MONTH_TICKS / HOUR_TICKS
    testing.expectf(t, away < HOURS_OFF, "hour %d: %.1f hours away from full", hour, away)
  }
  new_moon := (17 * 24 + 3) * HOUR_TICKS
  testing.expect(t, moon_fullness(new_moon) < 0.01)
  testing.expect(t, moon_age(new_moon - 2 * DAY_TICKS) > 0.9)
  testing.expect(t, moon_age(new_moon + 2 * DAY_TICKS) < 0.1)
}

@(test)
the_sun_rises_in_the_east_and_is_higher_in_summer :: proc(t: ^testing.T) {
  morning, evening := sun_way(sky_time_at(7 * HOUR_TICKS)), sun_way(sky_time_at(19 * HOUR_TICKS))
  testing.expect(t, morning.x > 0.8 && morning.y > 0)
  testing.expect(t, evening.x < -0.8 && evening.y > 0)
  noon := sun_way(sky_time_at(MOOD_HOURS[.Day] * HOUR_TICKS))
  testing.expect(t, noon.y > 0.85 && noon.z > 0)
  summer_hour, summer := highest(320, sun_way)
  winter_hour, winter := highest(138, sun_way)
  testing.expect(t, abs(summer_hour - 13) < 0.3 && abs(winter_hour - 13) < 0.3)
  testing.expect(t, abs(math.to_degrees(math.asin(summer)) - 75.4) < 0.5)
  testing.expect(t, abs(math.to_degrees(math.asin(winter)) - 28.6) < 0.5)
  for moment := 0; moment < MONTH_TICKS; moment += 5 * HOUR_TICKS {
    testing.expect(t, abs(linalg.length(sun_way(sky_time_at(moment))) - 1) < 0.001)
    testing.expect(t, abs(linalg.length(moon_way(sky_time_at(moment))) - 1) < 0.001)
  }
}

@(test)
the_full_moon_is_opposite_the_sun_and_each_night_later :: proc(t: ^testing.T) {
  full := MONTH_TICKS / 2 - 1_015_134
  testing.expect(t, linalg.dot(sun_way(sky_time_at(full)), moon_way(sky_time_at(full))) < -0.99)
  new_moon := full + MONTH_TICKS / 2
  testing.expect(
    t,
    linalg.dot(sun_way(sky_time_at(new_moon)), moon_way(sky_time_at(new_moon))) > 0.99,
  )
  first, _ := highest(0, moon_way)
  second, _ := highest(1, moon_way)
  testing.expectf(t, second - first > 0.4 && second - first < 1.2, "%f hours", second - first)
}

@(test)
the_date_goes_on_at_midnight_and_is_saved :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  for _ in 0 ..< DAY_HOURS - START_HOUR {
    state_step(state, {pressed = {.Time}})
  }
  testing.expect_value(t, day_now(state), 1)
  time := time_of_day(state)
  order := order_of_day(20)
  _, is_time := order_time(order)
  _, is_day := order_day(order_of_time(DAY_MINUTES - 1))
  testing.expect(t, !is_time && !is_day)
  state_step(state, {order = order})
  testing.expect_value(t, day_now(state), 20)
  testing.expect_value(t, time_of_day(state), time + 1)
  loaded := new(State)
  defer free(loaded)
  data: [size_of(Save)]u8
  save_write(state, data[:])
  state_init(loaded, 2)
  testing.expect(t, save_read(loaded, SAVE_VERSION, data[:]))
  testing.expect_value(t, moment_now(loaded), moment_now(state))
  state_step(state, {order = order_of_day(0)})
  testing.expect_value(t, day_now(state), 0)
  testing.expect_value(t, time_of_day(state), time + 2)
}

@(test)
an_online_date_follows_the_real_clock_and_not_the_nights :: proc(t: ^testing.T) {
  TODAY :: 28 * 365 * DAY_TICKS + DAY_TICKS / 3
  state := new(State)
  defer free(state)
  server_init(state, 3)
  date_follow(state, TODAY)
  time_set(state, 23 * HOUR_TICKS)
  day, moon := day_now(state), moon_way(sky_time(state))
  for _ in 0 ..< 2 * HOUR_TICKS {
    state_step(state, {})
    next := moon_way(sky_time(state))
    if !testing.expect(t, linalg.distance(next, moon) < 0.001) {
      return
    }
    moon = next
  }
  testing.expect_value(t, time_of_day(state), HOUR_TICKS)
  testing.expect_value(t, day_now(state), day)
  testing.expect_value(t, date_now(state), TODAY + 2 * HOUR_TICKS / 60)
  start := state.date_start
  date_follow(state, date_now(state) + 5)
  testing.expect_value(t, state.date_start, start)
  date_follow(state, TODAY + DAY_TICKS)
  testing.expect_value(t, day_now(state), day + 1)
}

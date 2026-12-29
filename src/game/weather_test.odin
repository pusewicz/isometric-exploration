#+build !js
#+build !freestanding
package game

import "core:testing"

import "../shared"

@(private = "file")
run :: proc(state: ^State, seconds: int) {
  for _ in 0 ..< seconds * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
}

@(test)
the_weather_starts_clear_and_visits_all_kinds :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 5)
  testing.expect_value(t, state.sky.kind, shared.Weather.Clear)
  testing.expect_value(t, state.sky.now, Weather_Values{})
  seen: bit_set[shared.Weather]
  for _ in 0 ..< 60 * 60 {
    before := state.sky
    run(state, 1)
    seen += {state.sky.kind}
    testing.expect(t, abs(state.sky.clouds - before.clouds) < 0.1)
    testing.expect(t, abs(state.sky.rain - before.rain) < 0.15)
    testing.expect(t, state.sky.rain == 0 || state.sky.clouds > 0.85)
  }
  testing.expect_value(t, seen, ~bit_set[shared.Weather]{})
}

@(test)
a_held_weather_stays_and_is_saved :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 5)
  weather_choose(state, .Storm)
  run(state, 300)
  testing.expect_value(t, state.sky.kind, shared.Weather.Storm)
  testing.expect_value(t, state.sky.now, WEATHERS[.Storm])
  testing.expect_value(t, state.sky.wetness, 1)
  weather_choose(state, .Clear)
  run(state, 200)
  testing.expect_value(t, state.sky.now, Weather_Values{})
  testing.expect_value(t, state.sky.wetness, 0)
}

@(test)
the_panel_row_saves_the_weather :: proc(t: ^testing.T) {
  state, loaded := new(State), new(State)
  defer free(state)
  defer free(loaded)
  state_init(state, 5)
  state.panel = true
  state.row = .Weather
  for _ in 0 ..< int(shared.Weather_Choice.Rain) {
    state_step(state, {pressed = {.Right}})
  }
  testing.expect_value(t, state.sky.choice, shared.Weather_Choice.Rain)
  data: [size_of(Save)]u8
  save_write(state, data[:])
  state_init(loaded, 6)
  testing.expect(t, save_read(loaded, SAVE_VERSION, data[:]))
  testing.expect_value(t, loaded.sky.choice, shared.Weather_Choice.Rain)
  testing.expect_value(t, loaded.sky.now, WEATHERS[.Rain])
}

@(test)
a_pinned_seed_has_its_weather_at_once :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  before := u64(len(shared.Mood) * len(shared.Palette_Choice) * len(shared.Rate_Choice))
  before *= u64(len(shared.Resolution) * (1 << len(shared.Feature)) * len(Exhibit))
  before *= CAMERA_PLACES * TURN_POSES
  for weather in shared.Weather {
    state_init(state, PINNED_SEEDS + u64(weather) * before)
    testing.expect_value(t, state.sky.kind, weather)
    testing.expect_value(t, state.sky.now, WEATHERS[weather])
    run(state, PINNED_STRIKE_SECONDS)
    testing.expect_value(t, state.sky.strikes, 1 if weather == .Storm else 0)
    run(state, 200)
    testing.expect_value(t, state.sky.kind, weather)
  }
}

@(test)
every_weather_can_be_held :: proc(t: ^testing.T) {
  held: bit_set[shared.Weather]
  for weather, choice in HELD_WEATHERS {
    kind, ok := weather.?
    testing.expect_value(t, ok, choice != .Automatic)
    if ok {
      held += {kind}
    }
  }
  testing.expect_value(t, held, ~bit_set[shared.Weather]{})
}

@(test)
only_a_storm_has_lightning_and_the_strikes_have_space :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 5)
  weather_choose(state, .Rain)
  run(state, 200)
  testing.expect_value(t, state.sky.strikes, 0)
  weather_choose(state, .Storm)
  last: u64
  strikes := 0
  for _ in 0 ..< 300 * shared.TICKS_PER_SECOND {
    state_step(state, {})
    if state.sky.strikes == strikes {
      continue
    }
    testing.expect_value(t, state.sky.strikes, strikes + 1)
    testing.expect(t, state_is_valid(state))
    if strikes > 0 {
      least := u64(STRIKE_LEAST_SECONDS * shared.TICKS_PER_SECOND)
      testing.expect(t, state.sky.strike.tick - last >= least)
    }
    strikes = state.sky.strikes
    last = state.sky.strike.tick
  }
  testing.expect(t, strikes >= 300 / 18 - 2)
}

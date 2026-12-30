#+build !js
#+build !freestanding
package game

import "core:testing"

import "../shared"

@(test)
the_player_pets_the_cat_and_it_follows :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 3)
  cat, player := &state.actors[.Cat], &state.actors[PLAYER]
  testing.expect_value(t, cat.activity, Activity.Sleep)
  testing.expect(t, order_is_possible(state, cat.hex))
  state_step(state, {order = order_of(cat.hex)})
  for _ in 0 ..< 15 * shared.TICKS_PER_SECOND {
    state_step(state, {})
    if state.cat.pets > 0 {
      break
    }
  }
  testing.expect_value(t, state.cat.pets, 1)
  testing.expect_value(t, cat.activity, Activity.Love)
  testing.expect(t, hex_distance(cat.hex, player.hex) <= CAT_REACH)
  state.fight.on = false
  state_step(state, {order = order_of(LEVEL_SPOTS[.Pump].at)})
  for _ in 0 ..< 25 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect_value(t, state.uses[.Pump], 1)
  testing.expect(t, hex_distance(cat.hex, player.hex) <= 7)
}

@(test)
a_pinned_picture_has_no_cat :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 7 * PINNED_SEEDS)
  testing.expect(t, state.pinned)
  testing.expect_value(t, state.actors[.Cat].activity, Activity.Away)
}

@(test)
the_radio_goes_through_its_stations :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  for station in ([?]Station{.Static, .Voice, .Tune, .Off}) {
    spot_use(state, .Radio)
    testing.expect_value(t, state.station, station)
  }
}

@(test)
the_radio_knows_the_next_weather :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 5)
  before := state.sky.kind
  next := weather_forecast(state)
  testing.expect_value(t, state.sky.kind, before)
  for _ in 0 ..< 3600 * shared.TICKS_PER_SECOND {
    state.tick += 1
    weather_step(state)
    if state.sky.kind != before {
      break
    }
  }
  testing.expect_value(t, state.sky.kind, next)
}

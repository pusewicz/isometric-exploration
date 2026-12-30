#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
count_sounds :: proc(fixture: ^Fixture) -> (count: int) {
  for request in fixture.frame.sounds {
    count += int(request.sound == int(Sound.Thunder) || request.sound == int(Sound.Thunder_Far))
  }
  return count
}

@(private = "file")
strike :: proc(fixture: ^Fixture, away: f32) {
  sky := &fixture.rules.sky
  sky.strikes += 1
  sky.strike = {fixture.rules.tick, away, 0.5}
}

@(test)
each_strike_has_one_thunder_and_a_near_one_comes_first :: proc(t: ^testing.T) {
  delays: [2]int
  for away, index in ([2]f32{0, 1}) {
    fixture := fixture_create()
    defer free(fixture)
    fixture_update(fixture)
    strike(fixture, away)
    thunder := 0
    for step in 0 ..< 6 * shared.TICKS_PER_SECOND {
      fixture_update(fixture)
      if count_sounds(fixture) > 0 {
        thunder += 1
        delays[index] = step
      }
      fixture.rules.tick += 1
    }
    testing.expect_value(t, thunder, 1)
  }
  testing.expect(t, delays[0] > 0 && delays[0] < delays[1])
}

@(test)
a_late_frame_still_has_the_thunder :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  strike(fixture, 1)
  fixture.rules.tick += 20 * shared.TICKS_PER_SECOND
  fixture_update(fixture)
  testing.expect_value(t, count_sounds(fixture), 1)
}

@(test)
a_flash_is_short_and_has_at_most_two_pulses :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.sky.now = game.WEATHERS[.Storm]
  fixture_update(fixture)
  dark := fixture.frame.stage.sun_color.g * fixture.frame.stage.clouds.light
  strike(fixture, 0)
  pulses := 0
  before := dark
  for _ in 0 ..< shared.TICKS_PER_SECOND {
    fixture_update(fixture)
    here := fixture.frame.stage.sun_color.g * fixture.frame.stage.clouds.light
    pulses += int(here > before + 0.3)
    before = here
    fixture.rules.tick += 1
  }
  testing.expect_value(t, pulses, 2)
  testing.expect(t, abs(before - dark) < 0.001)
}

@(test)
clear_weather_has_no_rain_sound :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  testing.expect_value(t, len(fixture.frame.loops), 3)
  fixture.rules.sky.now = game.WEATHERS[.Storm]
  fixture_update(fixture)
  testing.expect_value(t, len(fixture.frame.loops), 6)
}

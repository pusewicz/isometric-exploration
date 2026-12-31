#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(test)
the_light_changes_slowly_all_day :: proc(t: ^testing.T) {
  MINUTE :: game.HOUR_TICKS / 60
  STEP :: 0.03
  SUN_STEP :: 0.07
  FADE_STEP :: 0.06
  for first in ([?]int{0, 3, 10, 17, 24, 138, 320}) {
    start := first * game.DAY_TICKS
    last := daylight_of(game.sky_time_at(start))
    for time := MINUTE; time < game.DAY_TICKS; time += MINUTE {
      day := daylight_of(game.sky_time_at(start + time))
      sun := linalg.max(linalg.abs(day.sun_color - last.sun_color))
      ambient := linalg.max(linalg.abs(day.ambient_up - last.ambient_up))
      place := [2]int{first, time / MINUTE}
      testing.expectf(t, sun < SUN_STEP && ambient < STEP, "minute %v: %f", place, sun)
      testing.expectf(t, abs(day.lit - last.lit) < FADE_STEP, "minute %v", place)
      testing.expectf(t, abs(day.mist - last.mist) < FADE_STEP, "minute %v", place)
      testing.expectf(t, abs(day.fireflies - last.fireflies) < FADE_STEP, "minute %v", place)
      testing.expectf(t, abs(day.shadow - last.shadow) < STEP, "minute %v", place)
      if linalg.distance(day.sun, last.sun) > STEP {
        testing.expectf(t, linalg.max(day.sun_color) < STEP, "minute %v", place)
      }
      if day.lamp_shadows != last.lamp_shadows {
        dark := day.lit == 0 || linalg.max(day.sun_color) < STEP
        testing.expectf(t, dark, "minute %v", place)
      }
      last = day
    }
  }
}

@(test)
the_moon_lights_the_night_by_its_phase :: proc(t: ^testing.T) {
  night :: proc(day: int) -> f32 {
    light := daylight_of(game.sky_time_at(day * game.DAY_TICKS + 23 * game.HOUR_TICKS))
    return linalg.max(light.sun_color)
  }
  testing.expect(t, night(3) > 0.4)
  testing.expect(t, night(17) < 0.01)
  noon := daylight_of(game.sky_time_at(17 * game.DAY_TICKS + 13 * game.HOUR_TICKS))
  testing.expect(t, linalg.max(noon.sun_color) > 1)
}

@(test)
the_time_slider_gives_one_order_and_then_follows_the_clock :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  tweaks := new(shared.Tweaks)
  defer free(tweaks)
  input := shared.View_Input {
    seconds = 1.0 / 60,
    tweaks  = tweaks,
  }
  fixture_update(fixture, input)
  slider := fixture.frame.knobs[0]
  testing.expect_value(t, slider.value, game.START_HOUR)
  testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  shared.tweaks_set(tweaks, slider.key, 22.5)
  fixture_update(fixture, input)
  testing.expect_value(t, fixture.frame.order, game.order_of_time(22 * 60 + 30))
  game.state_step(rules, {order = fixture.frame.order})
  testing.expect_value(t, game.time_mood(rules), shared.Mood.Night)
  fixture_update(fixture, input)
  testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  testing.expect_value(t, fixture.frame.knobs[0].value, 22.5)
  days := fixture.frame.knobs[1]
  shared.tweaks_set(tweaks, days.key, 12)
  fixture_update(fixture, input)
  testing.expect_value(t, fixture.frame.order, game.order_of_day(12))
  rules.online.role = .Client
  shared.tweaks_set(tweaks, slider.key, 3)
  fixture_update(fixture, input)
  testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  testing.expect(t, fixture.frame.knobs[0].key != slider.key)
  testing.expect_value(t, len(tweaks.entries), 0)
}

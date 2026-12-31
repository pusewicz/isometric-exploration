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
  last := daylight_of(game.DAY_TICKS - MINUTE)
  for time := 0; time < game.DAY_TICKS; time += MINUTE {
    day := daylight_of(time)
    sun := linalg.max(linalg.abs(day.sun_color - last.sun_color))
    ambient := linalg.max(linalg.abs(day.ambient_up - last.ambient_up))
    testing.expectf(t, sun < STEP && ambient < STEP, "minute %d", time / MINUTE)
    testing.expectf(t, abs(day.lit - last.lit) < STEP, "minute %d", time / MINUTE)
    testing.expectf(t, abs(day.mist - last.mist) < STEP, "minute %d", time / MINUTE)
    testing.expectf(t, abs(day.fireflies - last.fireflies) < STEP, "minute %d", time / MINUTE)
    if linalg.distance(day.sun, last.sun) > STEP {
      testing.expectf(t, linalg.max(day.sun_color) < STEP, "minute %d", time / MINUTE)
    }
    if day.lamp_shadows != last.lamp_shadows {
      testing.expectf(
        t,
        day.lit == 0 || linalg.max(day.sun_color) < STEP,
        "minute %d",
        time / MINUTE,
      )
    }
    last = day
  }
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
  rules.online.role = .Client
  shared.tweaks_set(tweaks, slider.key, 3)
  fixture_update(fixture, input)
  testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  testing.expect(t, fixture.frame.knobs[0].key != slider.key)
  testing.expect_value(t, len(tweaks.entries), 0)
}

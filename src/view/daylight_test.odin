#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"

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

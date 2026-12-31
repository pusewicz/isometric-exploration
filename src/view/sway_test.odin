#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../shared"

@(private = "file")
LEAN_LIMIT :: 0.45

@(test)
lamps_swing_but_stay_near_their_hooks :: proc(t: ^testing.T) {
  for strong in ([]f32{0, 0.35, 1}) {
    least, most := f32(LEAN_LIMIT), f32(-LEAN_LIMIT)
    for step in 0 ..< 600 {
      time := f32(step) * 0.1
      past := wind_past(time, strong)
      lean := lamp_lean(&past, time, {3, 4})
      testing.expect(t, linalg.length(lean) < LEAN_LIMIT)
      least = min(least, lean.x)
      most = max(most, lean.x)
    }
    testing.expect(t, most - least > 0.05)
  }
}

@(test)
a_lamp_keeps_its_distance_from_the_hook :: proc(t: ^testing.T) {
  lantern := [3]f32{2, 2.38, 5}
  hook := lantern + {0, 0.35, 0}
  down := linalg.normalize([3]f32{0.3, -1, -0.1})
  moved := hang_point(lantern, lantern, down)
  testing.expect(t, abs(linalg.distance(moved, hook) - 0.35) < 0.0001)
  testing.expect(t, linalg.distance(linalg.normalize(moved - hook), down) < 0.0001)
  testing.expect(t, linalg.distance(hang_point(lantern, lantern, {0, -1, 0}), lantern) < 0.0001)
}

@(test)
only_the_tent_and_the_awning_are_cloths :: proc(t: ^testing.T) {
  testing.expect_value(t, cloth_custom("wall_canvas"), shared.CLOTH_CUSTOM)
  testing.expect_value(t, cloth_custom("wall_awning"), shared.CLOTH_CUSTOM + 1)
  testing.expect_value(t, cloth_custom("wall_right"), 0)
}

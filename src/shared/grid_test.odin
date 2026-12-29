#+build !js
#+build !freestanding
package shared

import "core:testing"

@(test)
the_pitch_is_one_angle :: proc(t: ^testing.T) {
  sum := f32(PITCH_SINE * PITCH_SINE + PITCH_COSINE * PITCH_COSINE)
  testing.expect(t, abs(sum - 1) < 0.0001)
}

@(test)
a_pixel_comes_back_from_the_ground :: proc(t: ^testing.T) {
  for resolution in Resolution {
    for output in ([?][2]int{{1280, 720}, {1920, 1080}, {2560, 1440}, {1137, 641}}) {
      grid := stage_grid(output, resolution)
      center := [2]f32{3.7, -5.2}
      for pixel in ([?][2]f32{{0.5, 0.5}, {101.5, 77.5}, {300.5, 199.5}}) {
        place := grid_to_ground(grid, center, pixel)
        back := world_to_grid(grid, center, {place.x, 0, place.y})
        testing.expectf(
          t,
          abs(back.x - pixel.x) < 0.01 && abs(back.y - pixel.y) < 0.01,
          "%v is not %v",
          back,
          pixel,
        )
      }
    }
  }
}

@(test)
the_size_of_a_figure_is_the_same_at_each_resolution :: proc(t: ^testing.T) {
  for resolution in Resolution {
    grid := stage_grid({1280, 720}, resolution)
    testing.expect_value(t, f32(grid.step) / grid.unit, 2 * PIXELS_PER_UNIT)
  }
}

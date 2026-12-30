#+build !js
#+build !freestanding
package shared

import "core:math"
import "core:math/linalg"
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
    testing.expect_value(t, f32(grid.step) / grid.unit, f32(720) / VIEW_UNITS)
  }
}

@(test)
each_window_shows_the_same_part_of_the_world :: proc(t: ^testing.T) {
  for lines := 360; lines <= 2880; lines += 1 {
    for resolution in ([?]Resolution{.Normal, .Fine}) {
      grid := stage_grid({lines * 16 / 9, lines}, resolution)
      units := f32(grid.visible.y) * grid.unit
      testing.expectf(
        t,
        abs(units / VIEW_UNITS - 1) < 0.12,
        "%v lines show %v units",
        lines,
        units,
      )
    }
  }
}

@(test)
a_frame_of_the_walk_moves_whole_pixels :: proc(t: ^testing.T) {
  for lines in ([?]int{641, 720, 900, 1080, 1440, 2160}) {
    for resolution in Resolution {
      grid := stage_grid({lines * 16 / 9, lines}, resolution)
      pixels := 1 / grid.unit / UNIT_STEP
      testing.expect(t, abs(pixels - math.round(pixels)) < 0.001)
    }
  }
}

@(test)
the_fine_picture_has_720_lines_or_540_on_a_screen_with_1080 :: proc(t: ^testing.T) {
  cases := [][2]int{{720, 720}, {1080, 540}, {1440, 720}, {2160, 720}}
  for c in cases {
    grid := stage_grid({c[0] * 16 / 9, c[0]}, .Fine)
    testing.expect_value(t, grid.visible.y, c[1])
    testing.expect_value(t, grid.visible.y * grid.step, c[0])
  }
}

@(test)
a_pixel_finds_its_ground_from_each_side :: proc(t: ^testing.T) {
  grid := stage_grid({1280, 720}, .Normal)
  center := [2]f32{3, -4}
  for index in 0 ..< 12 {
    turn := Turn{f32(index) * 0.5 - 3, f32(index % 3) * 0.3 - 0.2, f32(index % 4) * 0.5 - 0.5}
    place := [2]f32{5, 1}
    pixel := turn_to_grid(grid, turn, center, {place.x, 0, place.y})
    found := turn_to_ground(grid, turn, center, pixel)
    testing.expectf(t, linalg.length(found - place) < 0.001, "%v: %v", turn, found)
  }
}

#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
clicks :: proc(fixture: ^Fixture) -> (count: int) {
  for sound in fixture.frame.sounds {
    count += int(sound.sound == int(Sound.Click))
  }
  return count
}

@(test)
one_change_makes_one_click :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 0)
  game.state_step(&fixture.rules, {pressed = {.Mood}})
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 1)
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 0)
}

@(test)
a_click_orders_the_hexagon_under_the_pointer :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for output in ([][2]int{{640, 360}, {1280, 720}, {2560, 1440}, {1512, 982}}) {
    for resolution in shared.Resolution {
      fixture.rules.resolution = resolution
      layout := shared.picture_layout(output, .Window)
      grid := shared.stage_grid(output, resolution)
      fixture_update(fixture, layout = layout)
      center := fixture.frame.stage.center
      middle := game.hex_from_place(center)
      for offset in ([][2]int{{0, 0}, {-4, -3}, {5, 2}, {3, -4}}) {
        hex := game.Hex{middle.column + offset.x, middle.row + offset.y}
        place := game.hex_place(hex)
        pixel := shared.world_to_grid(grid, center, {place.x, 0, place.y}) * f32(grid.step)
        input := shared.View_Input {
          seconds = 1.0 / 60,
          pointer = {position = pixel, inside = true, clicked = true},
        }
        fixture_update(fixture, input, layout)
        testing.expect_value(t, fixture.frame.order, game.order_of(hex))
      }
    }
  }
}

@(test)
the_number_of_samples_is_always_even :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for resolution in shared.Resolution {
    fixture.rules.resolution = resolution
    fixture_update(fixture)
    samples := fixture.frame.stage.samples
    testing.expectf(t, samples >= 2 && samples % 2 == 0, "%v has %d samples", resolution, samples)
    testing.expect(t, samples <= shared.MAX_SAMPLES)
  }
}

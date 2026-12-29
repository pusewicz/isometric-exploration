#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"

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

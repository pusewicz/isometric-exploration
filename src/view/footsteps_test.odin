#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"

@(private = "file")
walk :: proc(fixture: ^Fixture, wetness: f32) -> (steps: int, most_puffs: int) {
  fixture.view.footsteps = {}
  goal := game.LEVEL_SPOTS[.Pump].hex
  game.state_step(&fixture.rules, {order = game.order_of(goal)})
  for _ in 0 ..< 240 {
    game.state_step(&fixture.rules, {})
    fixture.rules.sky.now = {}
    fixture.rules.sky.wetness = wetness
    fixture_update(fixture)
    puffs := 0
    for instance in fixture.frame.stage.instances {
      puffs += int(instance.custom >= SMOKE_KIND && instance.custom < SMOKE_KIND + 1)
    }
    most_puffs = max(most_puffs, puffs)
  }
  return fixture.view.footsteps.count, most_puffs
}

@(test)
feet_raise_dust_only_on_dry_ground :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  steps, puffs := walk(fixture, 0)
  testing.expectf(t, steps > 2 && puffs > 1, "%d steps and %d puffs", steps, puffs)
  wet := fixture_create()
  defer free(wet)
  steps, puffs = walk(wet, 1)
  testing.expect_value(t, steps, 0)
  testing.expect_value(t, puffs, 0)
}

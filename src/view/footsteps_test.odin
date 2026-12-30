#+build !js
#+build !freestanding
package view

import "core:fmt"
import "core:testing"

import "../game"
import "../protocol"
import "../shared"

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
      puffs += int(
        .Blended in instance.flags &&
        instance.custom >= SMOKE_KIND &&
        instance.custom < SMOKE_KIND + 1,
      )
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

@(test)
a_crowd_does_not_remove_the_dust_of_the_player :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  for index in 0 ..< 200 {
    name, _ := protocol.name_make(fmt.tprintf("Guest %d", index))
    hello := protocol.Hello {
      version = protocol.VERSION,
      name    = name,
    }
    _, reason := game.guest_add(rules, &hello)
    testing.expect_value(t, reason, protocol.Reason.None)
  }
  footsteps := &fixture.view.footsteps
  for tick in 0 ..< 600 {
    guest := game.Actor_Id(len(game.Actor_Id) + tick % 200)
    game.guest_order(rules, guest, u32(tick * 997 % (game.COLUMNS * game.ROWS)))
    game.state_step(rules, {})
    rules.sky.now = {}
    rules.sky.wetness = 0
    before := footsteps^
    fixture_update(fixture)
    for number in max(before.count, len(before.steps)) ..< footsteps.count {
      age := rules.tick - before.steps[number % len(before.steps)].tick
      testing.expectf(t, age >= shared.TICKS_PER_SECOND / 2, "a step of %d ticks vanished", age)
    }
  }
  testing.expect(t, footsteps.count > len(footsteps.steps))
}

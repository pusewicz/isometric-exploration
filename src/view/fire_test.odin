#+build !js
#+build !freestanding
package view

import "core:math"
import "core:slice"
import "core:testing"

import "../game"

@(private = "file")
fire_run :: proc(
  fixture: ^Fixture,
  frames, ticks: int,
  strong := false,
) -> (
  glow, least, most: f32,
) {
  least = max(f32)
  for _ in 0 ..< frames {
    for _ in 0 ..< ticks {
      game.state_step(&fixture.rules, {})
    }
    if strong {
      fixture.rules.flare_until = fixture.rules.tick + 1
    }
    fixture_update(fixture)
    here := fixture.view.fire.glow
    glow += here / f32(frames)
    least, most = min(least, here), max(most, here)
  }
  return glow, least, most
}

@(test)
the_fire_burns_from_the_first_frame_and_never_dies :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  testing.expect(t, fixture.frame.stage.fire.lit)
  testing.expect(t, fixture.view.fire.glow > FIRE_USUAL_GLOW / 3)
  glow, least, most := fire_run(fixture, 900, 4)
  testing.expectf(t, abs(glow / FIRE_USUAL_GLOW - 1) < 0.15, "The usual glow is %.4f", glow)
  testing.expectf(t, least > glow * 0.4, "The glow falls to %.4f of %.4f", least, glow)
  testing.expectf(t, most < glow * 2, "The glow goes to %.4f of %.4f", most, glow)
  for cell in fixture.view.fire.cells[fixture.view.fire.now] {
    testing.expect(t, cell.heat >= 0 && cell.heat < 2 && !math.is_nan(cell.flow.x + cell.flow.y))
  }
}

@(test)
a_flare_is_brighter :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  usual, _, _ := fire_run(fixture, 300, 4)
  strong, _, _ := fire_run(fixture, 300, 4, true)
  testing.expectf(t, strong > usual * 1.3, "The flare has %.4f, usual is %.4f", strong, usual)
}

@(test)
the_fire_does_not_depend_on_the_frame_rate :: proc(t: ^testing.T) {
  slow, fast := fixture_create(), fixture_create()
  defer free(slow)
  defer free(fast)
  fixture_update(slow)
  fixture_update(fast)
  fire_run(slow, 60, 8)
  fire_run(fast, 480, 1)
  testing.expect(t, slice.equal(slow.frame.stage.fire.cells[:], fast.frame.stage.fire.cells[:]))
}

#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../shared"

@(test)
gas_stays_behind_the_ghost_and_fades_after_he_stops :: proc(t: ^testing.T) {
  gas := new(Gas)
  defer free(gas)
  last := ghost_at(0).mood
  for tick in u64(0) ..< 6 * VISIT_TICKS {
    gas_follow(gas, tick)
    ghost := ghost_at(tick)
    if ghost.mood != last && ghost.mood == .Setup {
      testing.expectf(t, gas_amount(gas) > 0.5, "No mist at tick %d", tick)
      size := gas.high - gas.low
      testing.expectf(t, max(size.x, size.y) > 2, "The mist at tick %d is no trail", tick)
    }
    if ghost.mood != last && ghost.mood == .Laugh {
      testing.expectf(t, gas_amount(gas) < 1.5, "Too much mist is left at tick %d", tick)
    }
    if ghost.mood == .Breath {
      testing.expectf(t, gas_amount(gas) < 0.01, "The mist does not fade at tick %d", tick)
    }
    if ghost.mood == .Drift && gas_amount(gas) > 0.1 {
      away := linalg.max(gas.low - ghost.place.xz, ghost.place.xz - gas.high)
      testing.expectf(t, max(away.x, away.y) < 1, "The mist lost the ghost at tick %d", tick)
    }
    last = ghost.mood
  }
}

@(test)
gas_is_almost_the_same_for_a_player_who_comes_later :: proc(t: ^testing.T) {
  first, second := new(Gas), new(Gas)
  defer free(first)
  defer free(second)
  late := u64(DRIFT_MIDDLE)
  for tick in u64(0) ..= late {
    gas_follow(first, tick)
  }
  gas_follow(second, late)
  testing.expect(t, gas_amount(first) > 0.3)
  apart := abs(gas_amount(first) - gas_amount(second))
  testing.expectf(
    t,
    apart < 0.15 * gas_amount(first),
    "The mist differs by %f",
    apart / gas_amount(first),
  )
}

@(private = "file")
DRIFT_MIDDLE :: VISIT_TICKS + 5 * shared.TICKS_PER_SECOND

@(test)
ghost_colors_are_the_last_of_the_palette :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  stage := &fixture.frame.stage
  fixture.rules.camera.value = ghost_at(0).place.xz
  fixture_update(fixture)
  testing.expect_value(t, stage.palette_ghost, len(GHOST_COLORS))
  testing.expect_value(t, len(stage.palette), shared.MAX_PALETTE)
  first := len(stage.palette) - stage.palette_ghost
  for code, index in GHOST_COLORS {
    color := stage.palette[first + index]
    testing.expect_value(t, u32(color.r) << 16 | u32(color.g) << 8 | u32(color.b), code)
  }
}

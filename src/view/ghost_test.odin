#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(test)
ghost_stays_in_the_cemetery_and_moves_without_a_jump :: proc(t: ^testing.T) {
  low, high := game.hex_place(game.LEVEL_YARD_LOW), game.hex_place(game.LEVEL_YARD_HIGH)
  last := ghost_at(0)
  for tick in u64(1) ..= VISIT_TICKS * HAUNTS * HAUNTS {
    ghost := ghost_at(tick)
    place := ghost.place.xz
    inside := place.x > low.x && place.y > low.y && place.x < high.x && place.y < high.y
    step := linalg.distance(ghost.place, last.place)
    if !inside || step > 0.1 {
      testing.expectf(t, false, "tick %v: at %v after a step of %v", tick, place, step)
      return
    }
    last = ghost
  }
}

@(test)
ghost_tells_all_jokes_and_laughs_after_each :: proc(t: ^testing.T) {
  told: bit_set[0 ..< JOKES]
  for visit in u64(0) ..< JOKES {
    setup, end, laughs := Maybe(Text)(nil), Maybe(Text)(nil), 0
    for tick in visit * VISIT_TICKS ..< (visit + 1) * VISIT_TICKS {
      ghost := ghost_at(tick)
      text, ok := ghost_line(&ghost)
      switch ghost.mood {
      case .Drift:
        testing.expect(t, !ok)
      case .Setup:
        setup = text
      case .End:
        end = text
      case .Laugh:
        laughs += 1
      case .Breath:
        testing.expect_value(t, text, Text.Joke_Get_It)
      }
    }
    testing.expect_value(t, int(end.?), int(setup.?) + 1)
    testing.expect_value(t, laughs, LAUGH_TICKS)
    told += {(int(setup.?) - int(Text.Joke_1_Setup)) / 2}
  }
  testing.expect_value(t, card(told), JOKES)
}

@(test)
ghost_laughs_once_for_each_joke :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  count := 0
  for _ in 0 ..< VISIT_TICKS * 2 {
    game.state_step(&fixture.rules, {})
    fixture.rules.fight.phase = .Quiet
    before := fixture.rules.tick
    fixture_update(fixture)
    for sound in fixture.frame.sounds {
      if sound.sound == int(Sound.Ghost_Laugh) {
        count += 1
        ghost := ghost_at(before)
        testing.expect_value(t, ghost.mood, Ghost_Mood.Laugh)
      }
    }
  }
  testing.expect_value(t, count, 2)
}

@(test)
ghost_is_quiet_in_a_fight :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.tick = VISIT_TICKS / 2
  fixture.rules.fight.phase = .Fighting
  areas: Areas
  eye := eye_take(&fixture.rules, 0, fixture.frame.layout)
  ghost_speak(&fixture.rules, &eye, &areas, .English, &fixture.frame)
  testing.expect_value(t, len(areas), 0)
}

@(test)
ghost_brings_his_colors_and_takes_them_away :: proc(t: ^testing.T) {
  blues :: proc(fixture: ^Fixture) -> (count: int) {
    for code in GHOST_COLORS {
      wanted := [3]u8{u8(code >> 16), u8(code >> 8), u8(code)}
      for color in fixture.frame.stage.palette {
        if color == wanted {
          count += 1
          break
        }
      }
    }
    return count
  }
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.camera.value = ghost_at(0).place.xz
  fixture_update(fixture)
  testing.expect_value(t, blues(fixture), len(GHOST_COLORS))
  testing.expect_value(t, len(fixture.frame.stage.palette), shared.MAX_PALETTE)
  fixture.rules.camera.value = {0, -30}
  fixture_update(fixture)
  testing.expect_value(t, blues(fixture), 0)
}

@(test)
yard_draws_only_what_is_near :: proc(t: ^testing.T) {
  count :: proc(fixture: ^Fixture, place: [2]f32) -> int {
    fixture.rules.camera.value = place
    fixture_update(fixture)
    return len(fixture.frame.stage.instances)
  }
  fixture := fixture_create()
  defer free(fixture)
  far := count(fixture, {0, -30})
  camp := count(fixture, {0, 0})
  low, high := game.hex_place(game.LEVEL_YARD_LOW), game.hex_place(game.LEVEL_YARD_HIGH)
  yard := count(fixture, (low + high) / 2)
  testing.expectf(
    t,
    camp < yard && far < yard - 150,
    "far %v, camp %v, cemetery %v",
    far,
    camp,
    yard,
  )
}

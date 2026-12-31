#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
glowing :: proc(fixture: ^Fixture, hour: int, sky: game.Sky, tick: u64) -> int {
  rules := &fixture.rules
  rules.day_start = hour * game.HOUR_TICKS - int(tick % game.DAY_TICKS)
  rules.day_start = (rules.day_start + game.DAY_TICKS) % game.DAY_TICKS
  rules.tick = tick
  rules.sky.now = {}
  rules.sky.rain = sky.rain
  rules.sky.wind = sky.wind
  fixture_update(fixture)
  count := 0
  for instance in fixture.frame.stage.instances {
    count += int(.Glowing in instance.flags)
  }
  return count
}

@(test)
fireflies_glow_only_in_a_dry_night :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  MOMENTS :: 40
  night, windy := 0, 0
  for moment in 0 ..< MOMENTS {
    tick := u64(moment * 211)
    night += glowing(fixture, 0, {}, tick)
    windy += glowing(fixture, 0, {wind = 1}, tick)
  }
  testing.expectf(t, night > 4 * MOMENTS && night < 20 * MOMENTS, "%d at night", night)
  testing.expectf(t, windy > 0 && windy < night / 2, "%d in the wind, %d without", windy, night)
  testing.expect_value(t, glowing(fixture, 0, {rain = 1}, 600), 0)
  for hour in ([?]int{7, 12, 19}) {
    testing.expect_value(t, glowing(fixture, hour, {}, 600), 0)
  }
}

@(test)
few_fireflies_are_lit_on_a_screen :: proc(t: ^testing.T) {
  MOMENTS :: 60
  LIT :: 0.15
  reach := [2]f32{shared.VIEW_UNITS * 8.0 / 9, shared.VIEW_UNITS / (2 * shared.PITCH_SINE)}
  fixture := fixture_create()
  defer free(fixture)
  lit := 0
  for moment in 0 ..< MOMENTS {
    glowing(fixture, 0, {}, u64(moment * 211))
    for view in game.LEVEL_VIEWS {
      center := game.hex_place(view)
      for instance in fixture.frame.stage.instances {
        if .Glowing in instance.flags && instance.custom > LIT {
          away := linalg.abs([2]f32{instance.rows[0].w, instance.rows[2].w} - center)
          lit += int(away.x < reach.x && away.y < reach.y)
        }
      }
    }
  }
  mean := f32(lit) / f32(MOMENTS * len(game.LEVEL_VIEWS))
  testing.expectf(t, mean > 2 && mean < 4, "%.2f on a screen", mean)
}

@(test)
fireflies_stay_out_of_walls_and_rooms :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for step in 0 ..< 200 {
    glowing(fixture, 0, {}, u64(step * 97))
    for instance in fixture.frame.stage.instances {
      if .Glowing not_in instance.flags {
        continue
      }
      place := [2]f32{instance.rows[0].w, instance.rows[2].w}
      hex := game.hex_from_place(place)
      testing.expectf(
        t,
        !game.level_is_tall(hex) && !game.level_is_indoor(hex),
        "a firefly at %v",
        place,
      )
    }
  }
}

@(test)
fireflies_fly_without_a_jump :: proc(t: ^testing.T) {
  FASTEST :: 0.03
  SAME_LIGHT :: 0.15
  fixture := fixture_create()
  defer free(fixture)
  for start in ([?]u64{600, TIME_WRAP - 60, 5 * TIME_WRAP - 60}) {
    last: [dynamic; 512]shared.Instance
    for tick in start ..< start + 120 {
      glowing(fixture, 0, {}, tick)
      now: [dynamic; 512]shared.Instance
      for instance in fixture.frame.stage.instances {
        if .Glowing in instance.flags {
          append(&now, instance)
        }
      }
      for instance in now {
        if tick == start || instance.custom < SAME_LIGHT {
          continue
        }
        nearest := max(f32)
        for other in last {
          nearest = min(nearest, linalg.distance(place_of(instance), place_of(other)))
        }
        testing.expectf(t, nearest < FASTEST, "tick %d, a jump of %f", tick, nearest)
      }
      last = now
    }
  }
}

@(test)
fireflies_bring_their_colors_and_take_them_away :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  greens :: proc(fixture: ^Fixture) -> int {
    count := 0
    for code in FIREFLY_COLORS {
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
  glowing(fixture, 0, {}, 600)
  testing.expect_value(t, greens(fixture), len(FIREFLY_COLORS))
  testing.expect_value(t, len(fixture.frame.stage.palette), shared.MAX_PALETTE)
  glowing(fixture, 12, {}, 600)
  testing.expect_value(t, greens(fixture), 0)
  glowing(fixture, 0, {rain = 1}, 600)
  testing.expect_value(t, greens(fixture), 0)
}

@(private = "file")
place_of :: proc(instance: shared.Instance) -> [3]f32 {
  return {instance.rows[0].w, instance.rows[1].w, instance.rows[2].w}
}

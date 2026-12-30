#+build !js
#+build !freestanding
package view

import "core:image/png"
import "core:math"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
fire_glow :: proc(rules: ^game.State, ticks: int) -> (middle: f32) {
  for _ in 0 ..< ticks {
    game.state_step(rules, {})
    middle += fire_at(rules).glow / f32(ticks)
  }
  return middle
}

@(test)
the_light_of_the_fire_moves_around_its_usual_value :: proc(t: ^testing.T) {
  sum: f32
  for glow in shared.FIRE_GLOW {
    sum += glow
    testing.expectf(t, glow > 0.6 && glow < 1.7, "The glow is %.3f", glow)
  }
  testing.expect(t, math.abs(sum / shared.FIRE_FRAMES - 1) < 0.01)
}

@(test)
a_flare_is_brighter_and_ends :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  usual := fire_glow(rules, game.FLARE_TICKS)
  rules.flare_until = rules.tick + game.FLARE_TICKS
  before := fire_at(rules)
  strong := fire_glow(rules, game.FLARE_TICKS)
  testing.expectf(t, strong > usual * 1.3, "The flare has %.4f, usual is %.4f", strong, usual)
  testing.expect_value(t, fire_at(rules).size, before.size)
}

@(test)
rain_makes_the_fire_lower_and_wind_bends_it :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.sky = {}
  dry := fire_at(rules)
  rules.sky.rain, rules.sky.wind = 1, 1
  wet := fire_at(rules)
  testing.expect(t, wet.size.y < dry.size.y && wet.size.x == dry.size.x)
  testing.expect(t, wet.glow < dry.glow)
  testing.expect(t, wet.lean < dry.lean)
}

@(test)
the_fire_sheet_has_a_flame_in_each_frame :: proc(t: ^testing.T) {
  sheet, error := png.load_from_bytes(FIRE, {.alpha_add_if_missing})
  testing.expect_value(t, error, nil)
  defer png.destroy(sheet)
  columns, rows := shared.FIRE_COLUMNS, shared.FIRE_FRAMES / shared.FIRE_COLUMNS
  cell := shared.FIRE_CELL
  testing.expect_value(t, [2]int{sheet.width, sheet.height}, cell * [2]int{columns, rows})
  testing.expect_value(t, sheet.channels, 4)
  pixels := sheet.pixels[:]
  for frame in 0 ..< shared.FIRE_FRAMES {
    corner := cell * [2]int{frame % columns, frame / columns}
    hottest, edge: u8
    for y in 0 ..< cell.y {
      for x in 0 ..< cell.x {
        heat := pixels[((corner.y + y) * sheet.width + corner.x + x) * 4]
        hottest = max(hottest, heat)
        if y == 0 || x == 0 || x == cell.x - 1 {
          edge = max(edge, heat)
        }
      }
    }
    testing.expectf(t, hottest > 200, "The hottest value of frame %d is %d", frame, hottest)
    testing.expectf(t, edge == 0, "Frame %d touches its edge with %d", frame, edge)
  }
}

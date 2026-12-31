#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(test)
gusts_travel_with_the_wind :: proc(t: ^testing.T) {
  ahead, against: f32
  for index in 0 ..< 400 {
    place := [2]f32{f32(index % 20), f32(index / 20)} * 2 - 20
    now, later := wind_at(10, 0), wind_at(10.5, 0)
    here := gust_at(&now, place)
    ahead += abs(gust_at(&later, place + now.way * 2) - here)
    against += abs(gust_at(&later, place - now.way * 2) - here)
  }
  testing.expectf(t, ahead < against / 2, "%.2f with the wind, %.2f against it", ahead, against)
}

@(test)
gusts_of_the_dust_move_between_two_beats :: proc(t: ^testing.T) {
  beat, now := wind_at(10, 0), wind_at(10.05, 0)
  for &wave in beat.waves {
    wave.phase -= gust_travel(0.05) * linalg.length(wave.along)
  }
  for index in 0 ..< 400 {
    place := [2]f32{f32(index % 20), f32(index / 20)} * 2 - 20
    testing.expect(t, abs(gust_at(&beat, place) - gust_at(&now, place)) < 0.001)
  }
}

@(test)
gusts_come_and_go_at_each_place :: proc(t: ^testing.T) {
  for place in ([?][2]f32{{0, 0}, {15, -8}, {-20, 21}}) {
    low, high, middle: f32 = 1, 0, 0
    for step in 0 ..< 600 {
      wind := wind_at(f32(step) / 10, 0)
      gust := gust_at(&wind, place)
      low, high = min(low, gust), max(high, gust)
      middle += gust / 600
    }
    testing.expectf(t, low < 0.05 && high > 0.8, "From %.2f to %.2f at %v", low, high, place)
    testing.expectf(t, middle > 0.15 && middle < 0.5, "The middle is %.2f at %v", middle, place)
  }
}

@(test)
the_wind_has_the_direction_of_the_smoke :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  drift := puff_drift(&fixture.rules, 0, {})
  way := fixture.frame.stage.wind.way
  testing.expect(t, linalg.dot(linalg.normalize(drift), way) > 0.999)
}

@(test)
dust_needs_dry_ground :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  dust: [shared.Weather]f32
  for weather in shared.Weather {
    fixture.rules.sky.now = game.WEATHERS[weather]
    fixture.rules.sky.wetness = 1 if fixture.rules.sky.rain > 0 else 0
    fixture_update(fixture)
    dust[weather] = fixture.frame.stage.dust
  }
  testing.expect(t, dust[.Clear] > 0 && dust[.Overcast] > dust[.Clear])
  testing.expect(t, dust[.Rain] == 0 && dust[.Storm] == 0)
  fixture.rules.sky.now = {}
  fixture_update(fixture)
  testing.expect_value(t, fixture.frame.stage.dust, 0)
}

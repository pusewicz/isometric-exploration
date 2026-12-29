#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
count_flag :: proc(fixture: ^Fixture, flag: shared.Instance_Flag) -> (count: int) {
  for instance in fixture.frame.stage.instances {
    count += int(flag in instance.flags)
  }
  return count
}

@(test)
the_open_roof_still_stops_the_rain :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  all := len(fixture.frame.stage.instances)
  testing.expect_value(t, count_flag(fixture, .Only_Rain), 0)
  fixture.rules.actors[game.PLAYER].hex = game.LEVEL_SPOTS[.Lamp].hex
  fixture_update(fixture)
  testing.expect(t, count_flag(fixture, .Only_Rain) > 0)
  testing.expect_value(t, len(fixture.frame.stage.instances), all)
}

@(test)
the_rain_follows_the_weather :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for weather in shared.Weather {
    fixture.rules.sky.now = game.WEATHERS[weather]
    fixture.rules.sky.wetness = fixture.rules.sky.rain
    fixture_update(fixture)
    rain := &fixture.frame.stage.rain
    testing.expect_value(t, rain.amount, game.WEATHERS[weather].rain)
    testing.expect_value(t, rain.drips > 0, weather >= .Rain)
    testing.expect_value(t, rain.wetness, fixture.rules.sky.wetness)
  }
  fixture.rules.sky.now = {}
  fixture.rules.sky.wetness = 1
  fixture_update(fixture)
  testing.expect(t, fixture.frame.stage.rain.amount == 0 && fixture.frame.stage.rain.drips > 0)
}

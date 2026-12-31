#+build !js
#+build !freestanding
package view

import "core:math"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
HIGHEST_LIFT :: 0.7
@(private = "file")
MOST_FLASHES_PER_SECOND :: 3

@(private = "file", rodata)
SEQUENCE := [?]Sound{.Clank, .Clank, .Clank, .Clank, .Clank, .Grind, .Slam}

@(test)
the_door_moves_a_little_and_ends_where_it_was :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  for rate in shared.Rate_Choice {
    rules.rate = rate
    rules.alarm_until = rules.tick + game.ALARM_TICKS
    highest: f32
    for {
      bunker := bunker_at(rules)
      if !bunker.on {
        break
      }
      highest = max(highest, bunker.lift)
      testing.expect(t, bunker.lift >= 0 && bunker.power >= 0 && bunker.power <= 1)
      if rules.tick + 1 == rules.alarm_until {
        testing.expect_value(t, bunker.lift, 0)
        testing.expect_value(t, bunker.power, 0)
        testing.expect_value(t, bunker.shake, [2]f32{})
      }
      rules.tick += 1
    }
    testing.expectf(t, highest > 0.4 && highest < HIGHEST_LIFT, "%v: %v", rate, highest)
  }
}

@(test)
the_red_lights_do_not_flash_too_often :: proc(t: ^testing.T) {
  flashes := BEACONS * BEACON_FLASHES / f32(BEACON_TURN_SECONDS)
  testing.expect(t, flashes <= MOST_FLASHES_PER_SECOND)
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.alarm_until = rules.tick + game.ALARM_TICKS
  rises: [BEACONS]int
  before: [BEACONS]f32
  rising: [BEACONS]bool
  for {
    bunker := bunker_at(rules)
    if !bunker.on {
      break
    }
    for &last, index in before {
      flash := beacon_flash(&bunker, index)
      testing.expect(t, abs(flash - last) < 0.12)
      rises[index] += int(flash > last && !rising[index])
      rising[index] = flash > last
      last = flash
    }
    rules.tick += 1
  }
  for count in rises {
    testing.expectf(t, count >= 8 && count <= game.ALARM_SECONDS + 1, "%d flashes", count)
  }
}

@(test)
the_sequence_plays_each_sound_once_and_fits_in_the_frame :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.camera.value = game.hex_place(game.LEVEL_BUNKER)
  rules.camera.previous = rules.camera.value
  fixture_update(fixture)
  quiet := len(fixture.frame.stage.instances)
  rules.alarm_until = rules.tick + game.ALARM_TICKS
  heard := 0
  most := 0
  loops: bit_set[Sound;u64]
  events := fixture.view.events.count
  for rules.tick <= rules.alarm_until {
    fixture_update(fixture)
    for request in fixture.frame.sounds {
      sound := Sound(request.sound)
      if sound == .Clank || sound == .Grind || sound == .Slam {
        if testing.expect(t, heard < len(SEQUENCE)) {
          testing.expect_value(t, sound, SEQUENCE[heard])
        }
        heard += 1
      }
    }
    for request in fixture.frame.loops {
      loops += {Sound(request.sound)}
    }
    most = max(most, len(fixture.frame.stage.instances))
    testing.expect(t, len(fixture.frame.stage.lights) < shared.MAX_LIGHTS)
    rules.tick += 5
  }
  testing.expect_value(t, heard, len(SEQUENCE))
  testing.expect(t, loops >= {.Siren, .Motor})
  testing.expect_value(t, fixture.view.events.count, events + 1)
  testing.expectf(t, most > quiet + 60, "%d and %d", most, quiet)
  fixture_update(fixture)
  testing.expect(t, abs(len(fixture.frame.stage.instances) - quiet) < 12)
}

@(test)
a_click_on_the_door_is_an_order_to_open_it :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.camera.value = game.hex_place(game.LEVEL_BUNKER)
  rules.camera.previous = rules.camera.value
  layout := shared.picture_layout({1280, 720}, .Window)
  eye := eye_take(rules, 0, shared.layout_with_console(layout))
  door := game.LEVEL_DOOR
  hover :: proc(eye: ^Eye, rules: ^game.State, world: [3]f32) -> Maybe(game.Hex) {
    pointer := shared.View_Pointer {
      position = eye_canvas(eye, world) * eye.scale,
      inside   = true,
    }
    return eye_hover(eye, rules, &pointer)
  }
  for side in ([?]f32{0.05, 0.5, 0.95}) {
    place := math.lerp(door.low, door.high, side)
    for part in ([?]f32{0.1, 0.5, 0.9}) {
      hex := hover(&eye, rules, {place.x, door.top * part, place.y})
      testing.expect_value(t, hex, game.LEVEL_SPOTS[.Door].at)
    }
  }
  bunker := game.hex_place(game.LEVEL_BUNKER)
  testing.expect_value(t, hover(&eye, rules, {bunker.x, 0, bunker.y}), game.LEVEL_BUNKER)
}

@(test)
the_view_shakes_only_after_the_slam_and_near_the_door :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.camera.value = (game.LEVEL_DOOR.low + game.LEVEL_DOOR.high) / 2
  testing.expect_value(t, bunker_quake(rules), [2]f32{})
  rules.alarm_until = rules.tick + game.ALARM_TICKS
  first, last, most: f32
  for tick in 0 ..< game.ALARM_TICKS {
    quake := bunker_quake(rules)
    if quake != {} {
      last = f32(tick) * shared.TICK_SECONDS
      first = last if first == 0 else first
      most = max(most, abs(quake.x), abs(quake.y))
    }
    rules.tick += 1
  }
  testing.expect(t, abs(first - SLAM_AT) < 0.05)
  testing.expect(t, last < SLAM_AT + 1)
  testing.expect(t, most > 0.4 && most < 0.8)
  rules.alarm_until = rules.tick + game.ALARM_TICKS - u64(SLAM_AT * shared.TICKS_PER_SECOND) - 1
  testing.expect(t, bunker_quake(rules) != {})
  rules.camera.value.x -= 30
  testing.expect_value(t, bunker_quake(rules), [2]f32{})
}

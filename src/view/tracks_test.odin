#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
prints_count :: proc(tracks: ^Tracks) -> (count: int) {
  for prints in tracks.prints {
    for print in prints {
      count += int(print.left > 0)
    }
  }
  return count
}

@(private = "file")
seconds_until_gone :: proc(rain: f32, hex: game.Hex) -> int {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.sky.now = {
    rain = rain,
  }
  tracks := &fixture.view.tracks
  tracks.tick = rules.tick
  tracks.prints[game.hex_index(hex)][0] = {0, 1}
  for second in 1 ..= 1000 {
    rules.tick += shared.TICKS_PER_SECOND
    tracks_update(&fixture.view, rules)
    if prints_count(tracks) == 0 {
      return second
    }
  }
  return max(int)
}

@(test)
a_walk_leaves_one_print_on_each_hexagon :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  for &actor, id in rules.actors {
    if id != game.PLAYER {
      actor.activity = .Away
    }
  }
  game.state_step(rules, {order = game.order_of(game.LEVEL_SPOTS[.Pump].hex)})
  walked: [shared.TRACK_HEXES]bool
  for _ in 0 ..< 400 {
    game.state_step(rules, {})
    tracks_update(&fixture.view, rules)
    player := &rules.actors[game.PLAYER]
    if half := stride_half(player); half >= 0 {
      if half != fixture.view.strides[int(game.PLAYER)] {
        walked[game.hex_index(game.hex_from_place(game.actor_place(player)))] = true
      }
    }
    for index in 0 ..< game.actor_count(rules) {
      fixture.view.strides[index] = stride_half(game.actor_at(rules, game.Actor_Id(index)))
    }
  }
  hexes := 0
  for was, index in walked {
    if was {
      hexes += 1
      testing.expect(t, fixture.view.tracks.prints[index][0].left > 0)
    }
  }
  testing.expectf(t, hexes > 4, "only %d hexagons", hexes)
}

@(test)
a_print_stays_for_about_four_minutes_and_rain_washes_it_away :: proc(t: ^testing.T) {
  for hex in ([?]game.Hex{{4, 28}, {24, 56}, {40, 100}}) {
    calm := seconds_until_gone(0, hex)
    testing.expectf(t, calm >= 200 && calm <= 280, "%v: %d seconds in calm weather", hex, calm)
    storm := seconds_until_gone(1, hex)
    testing.expectf(t, storm >= 20 && storm <= 40, "%v: %d seconds in a storm", hex, storm)
  }
}

@(test)
another_world_has_no_old_prints :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.view.tracks.prints[0][0] = {0, 1}
  fixture_update(fixture)
  testing.expect_value(t, prints_count(&fixture.view.tracks), 1)
  fixture.rules.online.shown = !fixture.rules.online.shown
  fixture_update(fixture)
  testing.expect_value(t, prints_count(&fixture.view.tracks), 0)
}

#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
fixture_shot :: proc(fixture: ^Fixture, shooter: game.Actor_Id, damage: int) {
  rules := &fixture.rules
  target := game.fight_enemy(shooter)
  rules.actors[target].health = max(rules.actors[target].health - damage, 0)
  rules.fight.shot = {
    shooter = shooter,
    from    = rules.actors[shooter].hex,
    target  = rules.actors[target].hex,
    hit     = damage > 0,
    damage  = damage,
    tick    = rules.tick,
  }
  rules.fight.shots += 1
}

@(private = "file")
slow_seconds :: proc(fixture: ^Fixture) -> (seconds, deepest: f32) {
  for _ in 0 ..< 400 {
    fixture_update(fixture)
    if fixture.frame.slowness > 0 {
      seconds += 1.0 / 60
      deepest = max(deepest, fixture.frame.slowness)
    }
  }
  return seconds, deepest
}

@(test)
a_hit_slows_the_time_for_a_moment_and_a_miss_does_not :: proc(t: ^testing.T) {
  damages := [?]int{0, 1, 1000}
  lengths: [3]f32
  for damage, index in damages {
    fixture := fixture_create()
    defer free(fixture)
    fixture_fight(fixture)
    fixture_update(fixture)
    testing.expect_value(t, fixture.frame.slowness, 0)
    fixture_shot(fixture, game.PLAYER, damage)
    deepest: f32
    lengths[index], deepest = slow_seconds(fixture)
    testing.expect(t, deepest < 1)
    testing.expect_value(t, fixture.frame.slowness, 0)
  }
  testing.expect_value(t, lengths[0], 0)
  testing.expect(t, lengths[1] > 0.1 && lengths[1] < 0.3)
  testing.expect(t, lengths[2] > 4 && lengths[2] < 6)
}

@(test)
the_setting_stops_each_shake_of_the_view :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture)
  fixture_shot(fixture, .Raider, 5)
  fixture_update(fixture)
  rules := &fixture.rules
  layout := fixture.frame.layout
  shift := feel_shift(&fixture.view.feel)
  testing.expect(t, shift != 0)
  still := eye_take(rules, 0, layout)
  shaken := eye_take(rules, 0, layout, shift = shift, shake = true)
  off := eye_take(rules, 0, layout, shift = shift, shake = false)
  testing.expect(t, shaken.center != still.center)
  testing.expect_value(t, off.center, still.center)
}

@(test)
the_view_comes_to_rest_after_a_shot :: proc(t: ^testing.T) {
  for rate in ([?]f32{20, 60, 144}) {
    fixture := fixture_create()
    defer free(fixture)
    fixture_fight(fixture)
    fixture_update(fixture)
    fixture_shot(fixture, .Raider, 1000)
    for _ in 0 ..< int(rate * 2) {
      fixture_update(fixture, {seconds = 1 / rate})
      shift := feel_shift(&fixture.view.feel)
      testing.expectf(t, max(abs(shift.x), abs(shift.y)) < 0.8, "%v at %v", shift, rate)
    }
    shift := feel_shift(&fixture.view.feel)
    testing.expectf(t, max(abs(shift.x), abs(shift.y)) < 0.005, "%v at %v", shift, rate)
  }
}

@(test)
a_person_who_is_hit_never_lands_in_a_wall :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  for tried in 0 ..< 4000 {
    at := game.Hex{i16(tried * 7 % game.COLUMNS), i16(tried * 13 % game.ROWS)}
    if !game.level_is_open(at) {
      continue
    }
    actor := &rules.actors[game.PLAYER]
    actor.hex = at
    actor.activity = .Down
    rules.fight.shots = 1
    rules.fight.shot = {
      shooter = .Raider,
      from    = {at.column + i16(tried % 5) - 2, at.row + i16(tried % 3) + 1},
      target  = at,
      hit     = true,
    }
    place := person_place(rules, game.PLAYER)
    testing.expectf(
      t,
      game.level_is_open(game.hex_from_place(place)),
      "%v falls into %v",
      at,
      place,
    )
  }
}

@(test)
the_trail_of_the_health_reaches_the_health :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture)
  full := f32(fixture.rules.actors[game.PLAYER].health)
  fixture_shot(fixture, .Raider, 9)
  fixture_update(fixture)
  testing.expect_value(t, fixture.view.feel.health[game.PLAYER], full)
  for _ in 0 ..< 120 {
    fixture_update(fixture)
  }
  testing.expect_value(t, fixture.view.feel.health[game.PLAYER], full - 9)
}

@(test)
shells_fall_after_a_reload_and_land :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture)
  rules := &fixture.rules
  rules.actors[rules.fight.turn].shells = 0
  rules.fight.reloads += 1
  fixture_update(fixture)
  feel := &fixture.view.feel
  testing.expect_value(t, feel.casing_last, game.FULL_SHELLS)
  for index in 0 ..< feel.casing_last {
    casing := &feel.casings[index]
    lands := casing_lands(casing)
    testing.expect(t, lands > casing.tick && lands - casing.tick < 2 * shared.TICKS_PER_SECOND)
  }
}

@(private = "file")
fixture_last_hit :: proc(shooter: game.Actor_Id, shake := true) -> ^Fixture {
  fixture := fixture_create()
  fixture.settings.shake = shake
  fixture_fight(fixture)
  fixture_update(fixture)
  fixture_shot(fixture, shooter, 1000)
  fixture_update(fixture)
  return fixture
}

@(test)
the_camera_moves_in_on_the_last_hit_and_goes_back :: proc(t: ^testing.T) {
  fixture := fixture_last_hit(game.PLAYER)
  defer free(fixture)
  cinema := &fixture.view.feel.cinema
  testing.expect_value(t, cinema.who, game.Actor_Id.Raider)
  nearest: f32
  before := fixture.frame.stage.turn
  for _ in 0 ..< 600 {
    fixture_update(fixture)
    turn := fixture.frame.stage.turn
    testing.expect(t, abs(turn.zoom - before.zoom) < 0.05 && abs(turn.yaw - before.yaw) < 0.05)
    nearest = max(nearest, turn.zoom)
    before = turn
  }
  testing.expect(t, nearest > 1.4)
  testing.expect(t, !cinema.on)
  testing.expect_value(t, fixture.frame.stage.turn, shared.Turn{})
  testing.expect(t, !fixture.frame.stage.turned)
}

@(test)
a_click_ends_the_slow_motion_and_gives_no_order :: proc(t: ^testing.T) {
  fixture := fixture_last_hit(game.PLAYER)
  defer free(fixture)
  for _ in 0 ..< 60 {
    fixture_update(fixture)
  }
  click := shared.View_Input {
    seconds = 1.0 / 60,
    pointer = {position = {200, 200}, inside = true, clicked = true},
  }
  fixture_update(fixture, click)
  testing.expect_value(t, fixture.frame.order, shared.Order{})
  for _ in 0 ..< 150 {
    fixture_update(fixture)
  }
  testing.expect(t, !fixture.view.feel.cinema.on)
  testing.expect_value(t, fixture.frame.slowness, 0)
}

@(test)
the_camera_stays_with_the_player_until_the_fight_starts_again :: proc(t: ^testing.T) {
  fixture := fixture_last_hit(.Raider)
  defer free(fixture)
  fixture.rules.fight.phase = .Lost
  for _ in 0 ..< 600 {
    fixture_update(fixture)
  }
  cinema := &fixture.view.feel.cinema
  testing.expect_value(t, cinema.blend, 1)
  for _ in 0 ..< game.LOST_TICKS + 1 {
    game.state_step(&fixture.rules, {})
  }
  testing.expect_value(t, fixture.rules.fight.phase, game.Fight_Phase.Fighting)
  fixture_update(fixture)
  testing.expect(t, !cinema.on && !fixture.frame.stage.turned)
}

@(test)
without_camera_shake_the_last_hit_keeps_the_view :: proc(t: ^testing.T) {
  fixture := fixture_last_hit(game.PLAYER, shake = false)
  defer free(fixture)
  for _ in 0 ..< 120 {
    fixture_update(fixture)
    testing.expect(t, !fixture.frame.stage.turned)
  }
}

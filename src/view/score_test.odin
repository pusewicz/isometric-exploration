#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
gain_of :: proc(frame: ^shared.Frame, wanted: Sound) -> f32 {
  for loop in frame.loops {
    if loop.sound == int(wanted) {
      return loop.gain
    }
  }
  return -1
}

@(private = "file")
run_ticks :: proc(fixture: ^Fixture, ticks: int) {
  for _ in 0 ..< ticks {
    fixture.rules.tick += 1
    fixture_update(fixture, staged = false)
  }
}

@(test)
a_fight_changes_the_music_and_its_end_changes_it_back :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules, frame := &fixture.rules, &fixture.frame
  fixture_update(fixture, staged = false)
  testing.expect_value(t, gain_of(frame, .Music), CALM_GAIN)
  testing.expect_value(t, gain_of(frame, .Battle), -1)

  fixture_fight(fixture)
  fixture_update(fixture, staged = false)
  testing.expect_value(t, count_sound(frame, .Alarm), 1)
  testing.expect(t, gain_of(frame, .Battle) > 0)
  run_ticks(fixture, BATTLE_RISE_TICKS)
  testing.expect_value(t, count_sound(frame, .Alarm), 0)
  testing.expect_value(t, gain_of(frame, .Music), 0)
  testing.expect_value(t, gain_of(frame, .Battle), BATTLE_GAIN)

  rules.fight.phase = .Quiet
  run_ticks(fixture, BATTLE_SETTLE_TICKS / 2)
  testing.expect(t, gain_of(frame, .Music) > 0 && gain_of(frame, .Battle) > 0)
  rules.fight.phase = .Fighting
  run_ticks(fixture, 1)
  testing.expect(t, gain_of(frame, .Battle) > BATTLE_GAIN / 2)
  rules.fight.phase = .Quiet
  run_ticks(fixture, BATTLE_SETTLE_TICKS + 1)
  testing.expect_value(t, gain_of(frame, .Music), CALM_GAIN)
  testing.expect_value(t, gain_of(frame, .Battle), -1)
}

@(test)
the_battle_music_continues_after_a_defeat :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture, staged = false)
  run_ticks(fixture, BATTLE_RISE_TICKS)
  for phase in ([?]game.Fight_Phase{.Lost, .Fighting}) {
    fixture.rules.fight.phase = phase
    run_ticks(fixture, 1)
    testing.expect_value(t, gain_of(&fixture.frame, .Battle), BATTLE_GAIN)
    testing.expect_value(t, count_sound(&fixture.frame, .Alarm), 0)
  }
}

@(test)
a_view_that_starts_in_a_fight_has_the_battle_music :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  state_init(&fixture.view, &fixture.rules)
  fixture_update(fixture, staged = false)
  testing.expect_value(t, gain_of(&fixture.frame, .Battle), BATTLE_GAIN)
  testing.expect_value(t, count_sound(&fixture.frame, .Alarm), 0)
}

@(test)
all_loops_fit_in_a_fight_in_the_rain_and_the_radio_is_silent :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.sky.rain = 1
  fixture.rules.station = .Tune
  fixture_fight(fixture)
  fixture.rules.sky.rain = 1
  fixture_update(fixture, staged = false)
  run_ticks(fixture, BATTLE_RISE_TICKS)
  fixture.rules.camera.value = game.hex_place(game.LEVEL_HAND)
  fixture_update(fixture, staged = false)
  testing.expect(t, gain_of(&fixture.frame, .Hum) > 0)
  testing.expect(t, gain_of(&fixture.frame, .Downpour) > 0)
  testing.expect(t, gain_of(&fixture.frame, .Battle) > 0)
  testing.expect_value(t, gain_of(&fixture.frame, .Radio_Tune), 0)
}

@(test)
a_tick_that_goes_back_does_not_change_the_music :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture, staged = false)
  before := gain_of(&fixture.frame, .Battle)
  fixture.rules.tick = 0
  fixture_update(fixture, staged = false)
  testing.expect_value(t, gain_of(&fixture.frame, .Battle), before)
}

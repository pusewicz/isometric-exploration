#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
LAYOUT :: shared.Picture_Layout{{1280, 720}, {640, 360}, 2, {1280, 720}}

@(private = "file")
run_until :: proc(fixture: ^Fixture, tick: u64) {
  for fixture.rules.tick < tick {
    game.state_step(&fixture.rules, {})
    fixture_update(fixture, layout = LAYOUT, staged = false)
  }
}

@(private = "file")
said :: proc(fixture: ^Fixture) -> (text: string, ok: bool) {
  line := talk_line(&fixture.view.talk, &fixture.rules) or_return
  return TEXTS[fixture.settings.language][line.text], true
}

@(test)
the_villagers_talk_after_the_hints :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  run_until(fixture, TALK_FIRST_TICKS - 1)
  testing.expect_value(t, fixture.view.talk.script, Script.None)
  run_until(fixture, TALK_FIRST_TICKS + 1)
  testing.expect_value(t, fixture.view.talk.script, Script.Sea)
  testing.expect(t, shows(&fixture.frame, TEXTS[.English][.Talk_Sea_1]))
  run_until(fixture, TALK_FIRST_TICKS + LINE_TICKS + 1)
  testing.expect(t, !shows(&fixture.frame, TEXTS[.English][.Talk_Sea_1]))
  testing.expect(t, shows(&fixture.frame, TEXTS[.English][.Talk_Sea_2]))
  run_until(fixture, TALK_FIRST_TICKS + 3 * LINE_TICKS + 1)
  testing.expect_value(t, fixture.view.talk.script, Script.None)
}

@(test)
nobody_talks_in_a_pinned_picture :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  game.state_init(&fixture.rules, game.PINNED_SEEDS)
  state_init(&fixture.view, &fixture.rules)
  for fixture.rules.tick < 30 * shared.TICKS_PER_SECOND {
    game.state_step(&fixture.rules, {})
    fixture_update(fixture, layout = LAYOUT, staged = false)
    if !testing.expect_value(t, fixture.view.talk.script, Script.None) {
      return
    }
  }
}

@(test)
a_raid_and_a_win_change_the_talk :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules, talk := &fixture.rules, &fixture.view.talk
  run_until(fixture, TALK_FIRST_TICKS + 1)
  fixture_fight(fixture)
  fixture_update(fixture, layout = LAYOUT, staged = false)
  testing.expect(t, talk.script == .Raid_Tinker || talk.script == .Raid_Keeper)
  text, ok := said(fixture)
  testing.expect(t, ok && len(text) > 0)
  run_until(fixture, rules.tick + LINE_TICKS)
  testing.expect(t, shows(&fixture.frame, TEXTS[.English][.Talk_Raid_Raider]))
  rules.actors[.Raider].activity = .Down
  _, ok = said(fixture)
  testing.expect(t, !ok)
  run_until(fixture, rules.tick + 2)
  testing.expect_value(t, rules.fight.wins, 1)
  testing.expect(t, talk.script == .Win_Tinker || talk.script == .Win_Keeper)
  testing.expect(t, shows(&fixture.frame, TEXTS[.English][.Talk_Win_Drifter]))
}

@(test)
a_defeat_ends_the_talk_and_the_next_try_has_no_shout :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules, talk := &fixture.rules, &fixture.view.talk
  fixture_fight(fixture)
  fixture_update(fixture, layout = LAYOUT, staged = false)
  testing.expect(t, talk.script != .None)
  rules.actors[game.PLAYER].activity = .Down
  run_until(fixture, rules.tick + 2)
  testing.expect_value(t, rules.fight.phase, game.Fight_Phase.Lost)
  testing.expect_value(t, talk.script, Script.None)
  run_until(fixture, rules.tick + game.LOST_TICKS + 2)
  testing.expect_value(t, rules.fight.phase, game.Fight_Phase.Fighting)
  testing.expect_value(t, talk.script, Script.None)
}

@(test)
players_together_hear_the_same_talk :: proc(t: ^testing.T) {
  first, second := fixture_create(), fixture_create()
  defer free(first)
  defer free(second)
  scripts: bit_set[Script]
  for fixture in ([?]^Fixture{first, second}) {
    fixture.rules.online.role = .Client
    fixture.rules.online.shown = true
  }
  first.view.talk.told = 3
  spoken := 0
  for tick in u64(0) ..< 200 * shared.TICKS_PER_SECOND {
    for fixture in ([?]^Fixture{first, second}) {
      fixture.rules.tick = tick * 3
      if fixture == first || tick % 7 == 0 {
        fixture_update(fixture, layout = LAYOUT, staged = false)
      }
    }
    if tick % 7 != 0 {
      continue
    }
    one, one_ok := said(first)
    two, two_ok := said(second)
    testing.expect_value(t, one_ok, two_ok)
    testing.expect_value(t, one, two)
    if one_ok {
      scripts += {first.view.talk.script}
      spoken += 1
    }
  }
  testing.expect(t, spoken > 0 && card(scripts) == 4)
}

@(test)
each_line_fits_the_picture :: proc(t: ^testing.T) {
  atlas := atlas_size(t)
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules, talk := &fixture.rules, &fixture.view.talk
  input := shared.View_Input {
    prompts = longest_prompts(),
  }
  for language in shared.Language {
    fixture.settings.language = language
    for layout in each_layout() {
      for script in Script {
        for index in 0 ..< SCRIPTS[script].count {
          talk.script = script
          talk.start = 0
          rules.tick = u64(index * LINE_TICKS + 1)
          for panel in ([?]bool{false, true}) {
            rules.panel = panel
            fixture_update(fixture, input, layout, staged = false)
            fault := layout_fault(&fixture.frame.picture, atlas)
            if !testing.expectf(t, fault == "", "%v %v %v: %s", language, layout, script, fault) {
              return
            }
          }
        }
      }
    }
  }
}

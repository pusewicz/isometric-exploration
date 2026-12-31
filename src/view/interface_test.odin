#+build !js
#+build !freestanding
package view

import "core:mem"
import "core:strings"
import "core:testing"

import "../../build/atlas"
import "../game"
import "../shared"

@(private = "file", rodata)
NO_SCENES: [shared.Scene_Id]shared.Scene_Assets

@(private)
Fixture :: struct {
  rules:    game.State,
  view:     State,
  settings: shared.Settings,
  frame:    shared.Frame,
  scenes:   [shared.Scene_Id]shared.Scene_Assets,
}

@(private)
fixture_create :: proc() -> ^Fixture {
  fixture := new(Fixture)
  fixture.settings = shared.settings_default()
  fixture.scenes = scene_assets()
  game.state_init(&fixture.rules, 1)
  state_init(&fixture.view, &fixture.rules)
  return fixture
}

@(private)
fixture_update :: proc(
  fixture: ^Fixture,
  input := shared.View_Input{seconds = 1.0 / 60},
  layout := shared.Picture_Layout {
    shared.CANVAS_SMALLEST,
    shared.CANVAS_SMALLEST,
    1,
    shared.CANVAS_SMALLEST,
  },
  staged := true,
) {
  context.allocator = mem.panic_allocator()
  context.temp_allocator = mem.panic_allocator()
  input := input
  input.scenes = &fixture.scenes if staged else &NO_SCENES
  shared.frame_clear(&fixture.frame, layout)
  state_update(&fixture.view, &fixture.rules, input, &fixture.settings, &fixture.frame)
}

@(private)
fixture_fight :: proc(fixture: ^Fixture) {
  rules := &fixture.rules
  rules.actors[game.PLAYER].hex = {34, 22}
  rules.actors[.Raider].hex = {29, 22}
  rules.actors[.Raider].activity = .Stand
  rules.camera.target = game.hex_place({32, 22})
  game.state_step(rules, {})
  game.state_step(rules, {})
}

@(private = "file")
fixture_press :: proc(fixture: ^Fixture, actions: ..shared.Action) {
  for action in actions {
    fixture_update(fixture, {pressed = {action}})
  }
}

@(test)
the_whole_font_draws_inside_the_atlas :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  draw_text(&fixture.frame, " ~", {}, shared.WHITE)
  last := fixture.frame.sprites[len(fixture.frame.sprites) - 1]
  testing.expect_value(t, last.source - atlas.FONT.position, [2]f32{84, 40})
  draw_text(&fixture.frame, "Ż", {}, shared.WHITE)
  last = fixture.frame.sprites[len(fixture.frame.sprites) - 1]
  testing.expect_value(t, last.source - atlas.FONT.position, [2]f32{66, 56})
  testing.expect_value(t, text_width("aßc"), 18)
}

@(test)
each_language_has_all_texts_and_the_font_has_their_letters :: proc(t: ^testing.T) {
  for texts, language in TEXTS {
    for text, id in texts {
      testing.expectf(t, len(text) > 0, "%v has no text for %v", language, id)
      testing.expectf(t, font_has(text), "The font has not all letters of %v %v", language, id)
      english := TEXTS[.English][id]
      for mark in ([2]string{"%", "@"}) {
        same := strings.count(text, mark) == strings.count(english, mark)
        testing.expectf(t, same, "%v %v has a wrong number of %s", language, id, mark)
      }
      testing.expectf(t, text_width(text) <= 180, "%v %v is too wide", language, id)
    }
  }
}

@(test)
the_menu_pauses_and_changes_the_settings :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  testing.expect(t, !fixture.frame.paused)
  fixture_press(fixture, .Menu)
  testing.expect(t, fixture.frame.paused)
  fixture_press(fixture, .Down, .Primary, .Left)
  testing.expect_value(t, fixture.settings.volumes[.Master], 7)
  fixture_press(fixture, .Up, .Up, .Right)
  testing.expect_value(t, fixture.settings.language, shared.Language.German)
  fixture_press(fixture, .Menu, .Menu)
  testing.expect(t, !fixture.frame.paused)
  fixture_press(fixture, .Menu, .Up, .Primary)
  testing.expect(t, fixture.frame.quit)
}

@(test)
the_menu_asks_for_a_new_key :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_press(fixture, .Menu, .Down, .Down, .Primary, .Down, .Primary)
  action, waiting := fixture.frame.capture.?
  testing.expect(t, waiting)
  testing.expect_value(t, action, shared.Action.Down)
  fixture_update(fixture, {captured = true})
  testing.expect(t, fixture.frame.capture == nil)
  fixture.settings.keys[.Up] = 5
  fixture_press(fixture, .Up, .Up, .Up, .Primary)
  testing.expect_value(t, fixture.settings.keys, [shared.Action]int{})
}

@(test)
an_interruption_opens_the_menu :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture, {interrupted = true})
  testing.expect(t, fixture.frame.paused)
  testing.expect_value(t, len(fixture.frame.sounds), 0)
}

@(test)
a_missing_letter_in_a_key_name_selects_the_position_name :: proc(t: ^testing.T) {
  prompt: shared.Prompt
  append(&prompt.name, "Щ")
  append(&prompt.position_name, "O")
  testing.expect_value(t, prompt_text(&prompt), "O")
}

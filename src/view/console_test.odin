#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
click_at :: proc(place: [2]f32) -> shared.View_Input {
  return {seconds = 1.0 / 60, pointer = {position = place, inside = true, clicked = true}}
}

@(private = "file")
console_of :: proc(fixture: ^Fixture) -> Console {
  fixture_update(fixture, staged = false)
  pointer: shared.View_Pointer
  return console_take(&fixture.frame, &pointer)
}

@(private = "file")
click_button :: proc(fixture: ^Fixture, index: int) {
  console := console_of(fixture)
  box := button_box(&console, index)
  fixture_update(fixture, click_at(box.position + box.size / 2), staged = false)
}

@(private = "file")
click_line :: proc(fixture: ^Fixture, line: int, offset: [2]f32) {
  console := console_of(fixture)
  place := console.glass.position + {offset.x, offset.y + f32(line) * GLASS_LINE}
  fixture_update(fixture, click_at(place), staged = false)
}

@(test)
the_atlas_has_the_font_and_the_console :: proc(t: ^testing.T) {
  testing.expect_value(t, atlas_size(t), FONT_SHEET + {0, CONSOLE_SHEET.y})
  testing.expect_value(t, CONSOLE_SHEET.x, shared.CONSOLE_WIDTH)
}

@(test)
a_pinned_picture_has_no_console :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture, staged = false)
  layout := &fixture.frame.layout
  testing.expect_value(t, layout.world.x, layout.pixels.x - shared.CONSOLE_WIDTH)
  game.state_init(&fixture.rules, game.PINNED_SEEDS)
  state_init(&fixture.view, &fixture.rules)
  fixture_update(fixture, staged = false)
  testing.expect_value(t, layout.world, layout.pixels)
  testing.expect_value(t, len(fixture.frame.sprites), 0)
}

@(test)
the_buttons_press_only_what_is_possible :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  ACTIONS :: [?]shared.Action{.Reload, .End_Turn, .Center, .Turn, .Mood, .Primary}
  for action, index in ACTIONS {
    click_button(fixture, index)
    expected := shared.Actions{action} if index >= 2 else shared.Actions{}
    testing.expect_value(t, fixture.frame.pressed, expected)
  }
  fixture_fight(fixture)
  fixture.rules.actors[game.PLAYER].shells = 1
  for action, index in ACTIONS {
    click_button(fixture, index)
    testing.expect_value(t, fixture.frame.pressed, shared.Actions{action})
    testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  }
  click_button(fixture, len(ACTIONS))
  testing.expect_value(t, fixture.view.menu.page, Page.Main)
  for _, index in ACTIONS {
    click_button(fixture, index)
    testing.expect_value(t, fixture.frame.pressed, shared.Actions{})
  }
  click_button(fixture, len(ACTIONS))
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
}

@(test)
a_click_uses_the_items_of_the_menu :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.view.menu.page = .Main
  click_line(fixture, 0, {20, 12 + 14 + 7})
  testing.expect_value(t, fixture.view.menu.page, Page.Settings)
  click_line(fixture, 0, {GLASS_WIDTH - 1, 12 + 7})
  testing.expect_value(t, fixture.settings.volumes[.Master], shared.VOLUME_STEPS)
  click_line(fixture, 0, {GLASS_WIDTH - 6 * shared.VOLUME_STEPS + 1, 12 + 7})
  testing.expect_value(t, fixture.settings.volumes[.Master], 1)
  click_line(fixture, 0, {20, 12 + 14 + 7})
  testing.expect_value(t, fixture.view.menu.item, 1)
  testing.expect(t, fixture.settings.volumes[.Effects] > 0)
  testing.expect(t, fixture.frame.paused)
}

@(test)
a_click_changes_a_row_of_the_look_panel :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  rules.panel = true
  for row in ([?]game.Row{.Palette, .Shadows}) {
    click_line(fixture, int(row), {20, 4})
    testing.expect_value(t, fixture.frame.order, game.order_of_row(row))
    _, is_hex := game.order_hex(fixture.frame.order)
    testing.expect(t, !is_hex)
    game.state_step(rules, {order = fixture.frame.order})
    testing.expect_value(t, rules.row, row)
  }
  testing.expect(t, .Shadows not_in rules.features)
  rules.panel = false
  game.state_step(rules, {order = game.order_of_row(.Occlusion)})
  testing.expect(t, .Occlusion in rules.features)
}

@(test)
the_glass_keeps_the_events_of_a_fight :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture, staged = false)
  rules := &fixture.rules
  events := &fixture.view.events
  testing.expect_value(t, events.entries[events.count - 1].text, Text.Fight_Starts)
  rules.fight.shots += 1
  rules.fight.shot = {
    shooter = .Raider,
    hit     = true,
    damage  = 7,
  }
  fixture_update(fixture, staged = false)
  testing.expect_value(t, events.entries[events.count - 1], Event{.Raider_Hits, 7})
  count := events.count
  fixture_update(fixture, staged = false)
  testing.expect_value(t, events.count, count)
}

@(test)
long_texts_break_between_words :: proc(t: ^testing.T) {
  rest := "Klick zum Gehen oder Schießen"
  line, _ := next_line(&rest)
  testing.expect_value(t, line, "Klick zum Gehen oder")
  line, _ = next_line(&rest)
  testing.expect_value(t, line, "Schießen")
  _, more := next_line(&rest)
  testing.expect(t, !more)
  rest = "WWWWWWWWWWWWWWWWWWWWWWWWW"
  line, _ = next_line(&rest)
  testing.expect_value(t, len(line), 22)
  testing.expect_value(t, len(rest), 3)
}

@(test)
a_long_key_name_shows_that_it_is_cut :: proc(t: ^testing.T) {
  prompt: shared.Prompt
  buffer: [2 * shared.PROMPT_LIMIT]u8
  append(&prompt.name, "Right Shift")
  testing.expect_value(t, prompt_fit(buffer[:], &prompt, CONSOLE_BUTTON.x - 4), "Right Shift")
  clear(&prompt.name)
  append(&prompt.name, "Keypad Enter")
  testing.expect_value(t, prompt_fit(buffer[:], &prompt, CONSOLE_BUTTON.x - 4), "Keypad Ent.")
  testing.expect_value(t, prompt_fit(buffer[:], &prompt, 5), "")
}

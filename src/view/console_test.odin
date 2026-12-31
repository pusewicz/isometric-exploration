#+build !js
#+build !freestanding
package view

import "core:testing"

import "../../build/atlas"
import "../game"
import "../shared"

@(private = "file")
DESKTOP :: shared.Picture_Layout {
  shared.CANVAS_SMALLEST,
  shared.CANVAS_SMALLEST,
  1,
  shared.CANVAS_SMALLEST,
}

@(private = "file")
click_at :: proc(place: [2]f32) -> shared.View_Input {
  return {seconds = 1.0 / 60, pointer = {position = place, inside = true, clicked = true}}
}

@(private = "file")
console_of :: proc(fixture: ^Fixture, layout := DESKTOP) -> Console {
  input: shared.View_Input
  fixture_update(fixture, input, layout, staged = false)
  return console_take(&fixture.frame, &fixture.rules, &input, fixture.view.menu.page != .Closed)
}

@(private = "file")
click_button :: proc(fixture: ^Fixture, button: Button, layout := DESKTOP) {
  console := console_of(fixture, layout)
  box := button_box(&console, button)
  place := (box.position + box.size / 2) * f32(layout.scale)
  fixture_update(fixture, click_at(place), layout, staged = false)
}

@(private = "file")
click_line :: proc(fixture: ^Fixture, line: int, offset: [2]f32) {
  console := console_of(fixture)
  place := console.glass.position + {offset.x, offset.y + f32(line) * GLASS_LINE}
  fixture_update(fixture, click_at(place), staged = false)
}

@(test)
the_versions_of_a_sprite_have_one_size :: proc(t: ^testing.T) {
  testing.expect_value(t, atlas_size(t), atlas.SIZE)
  for piece in ([?]Box{atlas.CONSOLE_TOP, atlas.CONSOLE_SEGMENT, atlas.CONSOLE_BOTTOM}) {
    testing.expect_value(t, piece.size.x, shared.CONSOLE_WIDTH)
  }
  testing.expect_value(t, atlas.BUTTON_DOWN.size, atlas.BUTTON_UP.size)
  testing.expect_value(t, atlas.LAMP_SPEND.size, atlas.LAMP_LIT.size)
  testing.expect_value(t, atlas.LAMP_DARK.size, atlas.LAMP_LIT.size)
  testing.expect_value(t, atlas.SHELL_EMPTY.size, atlas.SHELL_LOADED.size)
  for versions in CURSORS {
    for cursor in versions {
      testing.expect_value(t, cursor.size, CURSOR_EXTENT)
    }
  }
  for row, y in ARROWS {
    for arrow, x in row {
      testing.expect_value(t, arrow.size, [2]f32{} if x == 1 && y == 1 else ARROW_EXTENT)
    }
  }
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
  for button in Button.Reload ..= Button.Primary {
    click_button(fixture, button)
    expected := button_action(&fixture.rules, button) if button >= .Center else shared.Actions{}
    testing.expect_value(t, fixture.frame.pressed, expected)
  }
  fixture_fight(fixture)
  fixture.rules.actors[game.PLAYER].shells = 1
  for button in Button.Reload ..= Button.Primary {
    click_button(fixture, button)
    testing.expect_value(t, fixture.frame.pressed, button_action(&fixture.rules, button))
    testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  }
  click_button(fixture, .Menu)
  testing.expect_value(t, fixture.view.menu.page, Page.Main)
  for button in Button.Reload ..= Button.Primary {
    click_button(fixture, button)
    testing.expect_value(t, fixture.frame.pressed, shared.Actions{})
  }
  click_button(fixture, .Menu)
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
}

@(test)
a_button_changes_the_full_screen :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  before := fixture.settings.full_screen
  click_button(fixture, .Full_Screen)
  testing.expect_value(t, fixture.settings.full_screen, !before)
  testing.expect_value(t, fixture.frame.pressed, shared.Actions{})
  console := console_of(fixture)
  box := button_box(&console, .Full_Screen)
  input := click_at(box.position + box.size / 2)
  input.screen_fixed = true
  fixture_update(fixture, input, staged = false)
  testing.expect_value(t, fixture.settings.full_screen, !before)
}

@(test)
a_low_picture_opens_the_glass_for_the_menu_and_the_panel :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  layout := shared.picture_layout({2868, 991}, .Window, 3)
  rules := &fixture.rules
  closed := console_of(fixture, layout)
  testing.expect(t, closed.compact && !closed.open)
  click_button(fixture, .Menu, layout)
  testing.expect_value(t, fixture.view.menu.page, Page.Main)
  opened := console_of(fixture, layout)
  testing.expect(t, opened.open && opened.glass.size.y > 160)
  testing.expect_value(t, button_box(&opened, .Reload), Box{})
  click_button(fixture, .Menu, layout)
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
  rules.panel = true
  panel := console_of(fixture, layout)
  testing.expect(t, panel.open)
  click_button(fixture, .Primary, layout)
  testing.expect_value(t, fixture.frame.pressed, shared.Actions{.Primary})
  fixture_fight(fixture)
  rules.actors[game.PLAYER].shells = 1
  fight := console_of(fixture, layout)
  testing.expect(t, !fight.open)
  click_button(fixture, .Reload, layout)
  testing.expect_value(t, fixture.frame.pressed, shared.Actions{.Reload})
}

@(test)
the_click_that_closes_the_menu_changes_no_row_of_the_look_panel :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.panel = true
  fixture.view.menu.page = .Main
  click_line(fixture, 0, {20, 12 + 7})
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
  testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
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
  last := &events.entries[events.count - 1]
  testing.expect_value(t, last.text, Text.Raider_Hits)
  testing.expect_value(t, last.value, 7)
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
  testing.expect_value(
    t,
    prompt_fit(buffer[:], &prompt, atlas.BUTTON_UP.size.x - 4),
    "Right Shift",
  )
  clear(&prompt.name)
  append(&prompt.name, "Keypad Enter")
  testing.expect_value(
    t,
    prompt_fit(buffer[:], &prompt, atlas.BUTTON_UP.size.x - 4),
    "Keypad Ent.",
  )
  testing.expect_value(t, prompt_fit(buffer[:], &prompt, 5), "")
}

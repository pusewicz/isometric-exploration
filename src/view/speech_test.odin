#+build !js
#+build !freestanding
package view

import "core:strings"
import "core:testing"

import "../game"
import "../protocol"
import "../shared"

@(private = "file")
FRIEND :: game.FIRST_GUEST
@(private = "file")
ONLINE :: shared.Online_Status{.Playing, .None}

@(private = "file")
fixture_online :: proc() -> ^Fixture {
  fixture := fixture_create()
  rules := &fixture.rules
  rules.online.role = .Client
  rules.online.status = ONLINE
  rules.guest_slots = 1
  start := rules.actors[game.PLAYER].hex
  rules.guests[0].hex = {start.column + 2, start.row}
  rules.guests[0].activity = .Stand
  append(&rules.names[0], "Ada")
  fixture_update(fixture, {online = ONLINE}, staged = false)
  return fixture
}

@(private = "file")
hear :: proc(fixture: ^Fixture, who: game.Actor_Id, text: string) {
  online := &fixture.rules.online
  speech := &online.heard[online.hears % game.SPEECH_LIMIT]
  speech^ = {
    who  = who,
    tick = fixture.rules.tick,
  }
  if game.is_guest(who) {
    speech.name = game.guest_name(&fixture.rules, who)^
  }
  append(&speech.words, text)
  online.hears += 1
}

@(private = "file")
type_text :: proc(fixture: ^Fixture, text: string, pressed: shared.Actions = {}) {
  input := shared.View_Input {
    online  = ONLINE,
    pressed = pressed,
  }
  append(&input.typed, text)
  fixture_update(fixture, input, staged = false)
}

@(private = "file")
glyphs :: proc(fixture: ^Fixture) -> (count: int) {
  for sprite in fixture.frame.sprites {
    count += int(sprite.extent == GLYPH_EXTENT && sprite.source.y >= GLYPH_ORIGIN.y)
  }
  return count
}

@(test)
the_font_has_all_letters_that_a_player_can_write :: proc(t: ^testing.T) {
  testing.expect(t, font_has(protocol.WORDS_EXTRA))
  for letter in ' ' ..= '~' {
    _, ok := font_glyph(letter)
    testing.expect(t, ok)
  }
}

@(test)
a_message_is_typed_and_sent :: proc(t: ^testing.T) {
  fixture := fixture_online()
  defer free(fixture)
  type_text(fixture, "", {.Say})
  testing.expect(t, fixture.frame.typing && fixture.frame.blocked)
  type_text(fixture, "Helloo")
  fixture_update(fixture, {online = ONLINE, erased = 1}, staged = false)
  testing.expect_value(t, fixture.frame.said.size, 0)
  type_text(fixture, "", {.Primary})
  testing.expect_value(t, shared.text_of(&fixture.frame.said), "Hello")
  testing.expect(t, !fixture.frame.typing && !fixture.frame.blocked)
  type_text(fixture, "")
  testing.expect_value(t, fixture.frame.said.size, 0)
}

@(test)
escape_closes_the_chat_and_not_the_game :: proc(t: ^testing.T) {
  fixture := fixture_online()
  defer free(fixture)
  type_text(fixture, "", {.Say})
  type_text(fixture, "Hello", {.Menu})
  testing.expect(t, !fixture.frame.typing)
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
  testing.expect_value(t, fixture.frame.said.size, 0)
  type_text(fixture, "", {.Say})
  fixture_update(fixture, staged = false)
  testing.expect(t, !fixture.frame.typing)
}

@(test)
the_chat_is_only_for_players_who_play_together :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture, {pressed = {.Say}}, staged = false)
  testing.expect(t, !fixture.frame.typing)
  testing.expect_value(t, button_action(&fixture.rules, .Reload), shared.Actions{.Reload})
  testing.expect(t, !fixture.frame.enter_says)
  fixture_update(fixture, {online = ONLINE}, staged = false)
  testing.expect(t, fixture.frame.enter_says)
  fixture_update(fixture, {online = ONLINE, pressed = {.Menu}}, staged = false)
  testing.expect(t, !fixture.frame.enter_says)
  fixture.rules.online.role = .Client
  testing.expect_value(t, button_action(&fixture.rules, .Reload), shared.Actions{.Say})
}

@(test)
a_fast_writer_keeps_the_text_and_waits :: proc(t: ^testing.T) {
  fixture := fixture_online()
  defer free(fixture)
  for game.online_say(&fixture.rules, "Hello") {
    buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
    for game.online_send(&fixture.rules, buffer[:]) != nil {
    }
  }
  type_text(fixture, "", {.Say})
  type_text(fixture, "More", {.Primary})
  testing.expect(t, fixture.frame.typing)
  testing.expect_value(t, fixture.frame.said.size, 0)
  testing.expect_value(t, shared.text_of(&fixture.view.saying.words), "More")
}

@(test)
words_show_over_the_head_and_in_the_glass :: proc(t: ^testing.T) {
  fixture := fixture_online()
  defer free(fixture)
  before := glyphs(fixture)
  events := fixture.view.events.count
  hear(fixture, FRIEND, "Hello")
  hear(fixture, game.PLAYER, "Hi")
  fixture_update(fixture, {online = ONLINE}, staged = false)
  testing.expect_value(t, fixture.view.events.count, events + 2)
  testing.expect_value(t, len(fixture.frame.sounds), 1)
  balloons := 2 * (len("Hello") + len("Hi"))
  lines := 2 * (len("Ada: Hello") + len("You: Hi"))
  testing.expect_value(t, glyphs(fixture), before + balloons + lines)
  fixture_update(fixture, {online = ONLINE}, staged = false)
  testing.expect_value(t, fixture.view.events.count, events + 2)
  fixture.rules.names[0][0] = 'I'
  fixture_update(fixture, {online = ONLINE}, staged = false)
  testing.expect_value(t, glyphs(fixture), before + balloons + lines - 2 * len("Hello"))
  fixture.rules.tick += BALLOON_TICKS
  fixture.view.talk.next = max(u64)
  fixture_update(fixture, {online = ONLINE}, staged = false)
  testing.expect_value(t, glyphs(fixture), before + lines)
}

@(test)
long_messages_fit_each_picture :: proc(t: ^testing.T) {
  atlas := atlas_size(t)
  words := [?]string {
    strings.repeat("W", protocol.WORDS_LETTERS, context.temp_allocator),
    strings.repeat("Wwwwww ", 11, context.temp_allocator),
    strings.repeat("w ", 40, context.temp_allocator),
  }
  for layout in each_layout() {
    for language in shared.Language {
      fixture := fixture_online()
      defer free(fixture)
      fixture.settings.language = language
      rules := &fixture.rules
      start := rules.actors[game.PLAYER].hex
      rules.guest_slots = 12
      for &guest, index in rules.guests[:rules.guest_slots] {
        guest.hex = {start.column + i16(index % 4) - 2, start.row + i16(index / 4) - 1}
        guest.activity = .Walk
        clear(&rules.names[index])
        append(&rules.names[index], "WWWWWWWWWWWWWWWW")
        hear(
          fixture,
          game.FIRST_GUEST + game.Actor_Id(index),
          strings.trim_space(words[index % len(words)]),
        )
      }
      hear(fixture, game.PLAYER, words[0])
      input := shared.View_Input {
        online  = ONLINE,
        prompts = longest_prompts(),
        pressed = {.Say},
      }
      for step in 0 ..< 3 {
        fixture_update(fixture, input, layout, staged = false)
        fault := layout_fault(&fixture.frame.picture, atlas)
        if !testing.expectf(t, fault == "", "%v, %v, step %d: %s", layout, language, step, fault) {
          return
        }
        input.pressed = {}
        if step == 0 {
          append(&input.typed, words[1])
        }
      }
    }
  }
}

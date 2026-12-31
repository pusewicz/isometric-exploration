#+build !js
#+build !freestanding
package view

import "core:testing"
import "core:unicode/utf8"

import "../game"
import "../shared"

@(private = "file")
SMALLEST_LETTERS :: 25
@(private = "file")
MOST_SPEECH_LINES :: 7
@(private = "file")
FACTS :: [?]game.Facts{{}, {.Wanted, .Depth}, {.Wanted, .Depth, .Button}, {.Depth, .Coat}}

@(private = "file")
dialog_start :: proc(fixture: ^Fixture, topic: game.Topic) {
  rules := &fixture.rules
  who := game.topic_rule(topic).who
  player := rules.actors[game.PLAYER].hex
  rules.actors[who].hex = {player.column, player.row - 1}
  rules.actors[who].activity = .Talk
  rules.dialog = {
    open  = true,
    topic = topic,
  }
}

@(private = "file")
line_shows :: proc(frame: ^shared.Frame, text: string, letters: int) -> bool {
  rest := text
  for line in next_line(&rest, letters) {
    if !shows(frame, line) {
      return false
    }
  }
  return true
}

@(test)
all_words_of_the_strangers_fit_the_font_and_the_labels :: proc(t: ^testing.T) {
  for language in shared.Language {
    for text, topic in SPEECHES[language] {
      lines := 0
      rest := text
      for _ in next_line(&rest, SMALLEST_LETTERS) {
        lines += 1
      }
      testing.expectf(t, (lines > 0) == (topic != .None), "%v %v is empty", language, topic)
      testing.expectf(t, lines <= MOST_SPEECH_LINES, "%v %v: %d lines", language, topic, lines)
      testing.expectf(t, font_has(text), "The font has not all letters of %v %v", language, topic)
    }
    for text, reply in REPLY_TEXTS[language] {
      letters := utf8.rune_count_in_string(text)
      testing.expectf(t, letters > 0 && letters <= 2 * GLASS_LETTERS, "%v %v", language, reply)
      testing.expectf(t, font_has(text), "The font has not all letters of %v %v", language, reply)
    }
    for lines, meeting in MEETING_TEXTS[language] {
      for text in lines {
        width := text_width(text)
        testing.expectf(t, width > 0 && width <= 180, "%v %v: %s", language, meeting, text)
        testing.expectf(t, font_has(text), "The font has not all letters of %s", text)
      }
    }
  }
}

@(test)
each_topic_shows_its_words_and_all_replies :: proc(t: ^testing.T) {
  atlas := atlas_size(t)
  fixture := fixture_create()
  defer free(fixture)
  for language in shared.Language {
    fixture.settings.language = language
    for topic in game.Topic {
      if topic == .None {
        continue
      }
      dialog_start(fixture, topic)
      for facts in FACTS {
        fixture.rules.save.facts = facts
        for layout in each_layout() {
          touch := layout.scale > shared.picture_layout(layout.pixels, .Window).scale
          input := shared.View_Input {
            seconds = shared.TICK_SECONDS,
            touch   = touch,
            prompts = longest_prompts(),
          }
          fixture_update(fixture, input, layout, staged = false)
          frame := &fixture.frame
          fault := layout_fault(&frame.picture, atlas)
          canvas := shared.world_canvas(frame)
          letters := min(SPEECH_LETTERS, int((canvas.x - LABEL_MARGIN) / GLYPH_EXTENT.x))
          said := line_shows(frame, SPEECHES[language][topic], letters)
          answers := true
          for reply in game.dialog_replies(&fixture.rules) {
            answers &&= line_shows(frame, REPLY_TEXTS[language][reply], GLASS_LETTERS)
          }
          right := fault == "" && said && answers
          testing.expectf(
            t,
            right,
            "%v %v %v: said %v, answers %v, %s",
            language,
            topic,
            layout.canvas,
            said,
            answers,
            fault,
          )
          if !right {
            return
          }
        }
      }
    }
  }
}

@(test)
nobody_else_talks_into_a_dialog :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  layout := shared.picture_layout({1280, 720}, .Window)
  rules := &fixture.rules
  player := rules.actors[game.PLAYER].hex
  rules.actors[.Tinker].hex = {player.column + 2, player.row}
  rules.actors[.Keeper].hex = {player.column - 2, player.row}
  rules.tick = TALK_FIRST_TICKS
  gossip := TEXTS[.English][.Talk_Sea_1]
  fixture_update(fixture, {seconds = shared.TICK_SECONDS}, layout)
  testing.expect(t, shows(&fixture.frame, gossip))
  dialog_start(fixture, .Peddler_Hello)
  fixture_update(fixture, {seconds = shared.TICK_SECONDS}, layout)
  testing.expect(t, !shows(&fixture.frame, gossip))
}

@(test)
a_click_on_a_reply_gives_its_order :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  dialog_start(fixture, .Peddler_Hello)
  layout := shared.layout_with_console(shared.picture_layout({1280, 720}, .Window))
  seen: bit_set[0 ..< game.MOST_REPLIES]
  for y in 0 ..< 180 {
    input := shared.View_Input {
      seconds = shared.TICK_SECONDS,
      pointer = {position = {1140, f32(y * 4)}, inside = true, clicked = true},
    }
    fixture_update(fixture, input, layout, staged = false)
    if row, ok := game.order_reply(fixture.frame.order); ok {
      seen += {row}
    }
  }
  testing.expect_value(t, seen, bit_set[0 ..< game.MOST_REPLIES]{0, 1})
}

@(test)
a_click_on_the_body_of_a_stranger_talks_to_them :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  layout := shared.picture_layout({1280, 720}, .Window)
  player := rules.actors[game.PLAYER].hex
  for id in game.STRANGERS {
    rules.actors[id].hex = {player.column + 4, player.row}
    eye := eye_take(rules, 0, shared.layout_with_console(layout))
    place := game.actor_place(&rules.actors[id])
    pointer := shared.View_Pointer {
      position = eye_canvas(&eye, {place.x, 1.5, place.y}) * eye.scale,
      inside   = true,
      clicked  = true,
    }
    fixture_update(fixture, {seconds = shared.TICK_SECONDS, pointer = pointer}, layout)
    testing.expect_value(t, fixture.frame.order, game.order_of(rules.actors[id].hex))
    name := TEXTS[.English][STRANGER_NAMES[id]]
    testing.expectf(t, shows(&fixture.frame, name), "%s is not there", name)
    rules.actors[id].hex = game.POSTS[id][0]
  }
}

@(test)
the_door_answers_and_the_sea_is_behind_it :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  sounds := [2]Sound{.Knock, .Door_Sea}
  for topic, index in ([2]game.Topic{.Doorman_Knock, .Doorman_Waves}) {
    fixture_update(fixture)
    dialog_start(fixture, topic)
    fixture.rules.dialog.turns = index + 1
    for updates in 0 ..< 2 {
      fixture_update(fixture)
      heard := 0
      for sound in fixture.frame.sounds {
        heard += int(sound.sound == int(sounds[index]))
      }
      testing.expect_value(t, heard, 1 - updates)
    }
    testing.expect_value(t, door_is_open(&fixture.rules), topic == .Doorman_Waves)
  }
}

@(test)
a_favor_shows_in_the_glass_once :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  before := fixture.view.events.count
  fixture.rules.save.facts = {.Button}
  fixture_update(fixture)
  fixture_update(fixture)
  testing.expect_value(t, fixture.view.events.count, before + 1)
}

@(test)
each_actor_has_its_own_outline :: proc(t: ^testing.T) {
  seen: bit_set[0 ..< FIRST_PROP_ID]
  for id in game.Actor_Id {
    outline := actor_outline(id)
    testing.expectf(t, outline not_in seen, "%v shares its outline", id)
    testing.expect(t, outline != PUFF_ID && outline != DEBRIS_ID && outline != WATER_ID)
    seen += {outline}
  }
}

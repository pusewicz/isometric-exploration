package view

import "core:strings"

import "../game"
import "../protocol"
import "../shared"

@(private)
MAX_BALLOONS :: 8
@(private)
BALLOON_TICKS :: 7 * shared.TICKS_PER_SECOND
@(private = "file")
BALLOON_LETTERS :: 28
@(private = "file")
NAME_ROOM :: LABEL_HEIGHT + 1
@(private = "file")
BAR_HEIGHT :: 12
@(private = "file")
BAR_EDGE :: 2
@(private = "file")
CARET :: "_"

Saying :: struct {
  open:  bool,
  words: shared.Text_Setting,
}

@(private)
speech_update :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  online := &rules.online
  others := false
  for index in max(state.hears, online.hears - game.SPEECH_LIMIT) ..< online.hears {
    speech := &online.heard[index % game.SPEECH_LIMIT]
    others |= speech.who != game.PLAYER
    event_put(&state.events, {text = .You, name = speech.name, words = speech.words})
  }
  if others {
    shared.frame_sound(frame, int(Sound.Click), group = .Interface, gain = 0.3, pitch = 1.5)
  }
}

@(private)
saying_update :: proc(
  state: ^State,
  rules: ^game.State,
  input: ^shared.View_Input,
  frame: ^shared.Frame,
) {
  saying := &state.saying
  if input.online.state != .Playing || state.menu.page != .Closed {
    saying^ = {}
    return
  }
  if !saying.open {
    if .Say in input.pressed {
      when ODIN_OS == .JS {
        frame.online = .Say
      } else {
        saying.open = true
      }
    }
    return
  }
  for _ in 0 ..< input.erased {
    shared.text_erase(&saying.words)
  }
  shared.text_add(&saying.words, string(input.typed[:]), protocol.WORDS_LETTERS)
  pressed := input.pressed
  input.pressed = {}
  if pressed & {.Menu, .Say} != {} {
    saying^ = {}
  } else if .Primary in pressed {
    if strings.trim_space(shared.text_of(&saying.words)) == "" {
      saying^ = {}
    } else if game.online_can_say(rules) {
      frame.said = saying.words
      saying^ = {}
    } else {
      event_add(&state.events, .Say_Wait)
    }
  }
}

@(private)
saying_draw :: proc(
  saying: ^Saying,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if !saying.open {
    return
  }
  canvas := shared.world_canvas(frame)
  size := [2]f32{canvas.x - 2 * BAR_EDGE, BAR_HEIGHT}
  bar := Box{{BAR_EDGE, canvas.y - BAR_HEIGHT - BAR_EDGE}, size}
  append(areas, bar)
  draw_box(frame, bar.position, bar.size, BACK_COLOR)
  at := bar.position + {3, 2}
  room := size.x - 6 - text_width(CARET)
  words := shared.text_of(&saying.words)
  if words == "" {
    draw_text(frame, text_end(TEXTS[language][.Say_Keys], room), at, ACCENT)
    return
  }
  words = text_end(words, room)
  draw_text(frame, words, at, LIGHT)
  draw_text(frame, CARET, at + {text_width(words), 0}, ACCENT)
}

@(private)
balloons_draw :: proc(rules: ^game.State, eye: ^Eye, areas: ^Areas, frame: ^shared.Frame) {
  if eye.bent {
    return
  }
  online := &rules.online
  shown: [dynamic; MAX_BALLOONS]game.Actor_Id
  letters := int((shared.world_canvas(frame).x - LABEL_MARGIN) / GLYPH_EXTENT.x)
  speeches: for age in 0 ..< min(online.hears, game.SPEECH_LIMIT) {
    speech := &online.heard[(online.hears - 1 - age) % game.SPEECH_LIMIT]
    if rules.tick - speech.tick >= BALLOON_TICKS || len(shown) == cap(shown) {
      return
    }
    for id in shown {
      if id == speech.who {
        continue speeches
      }
    }
    actor := game.actor_at(rules, speech.who)
    head := head_of(rules, eye, speech.who)
    if game.is_guest(speech.who) {
      if string(game.guest_name(rules, speech.who)[:]) != string(speech.name[:]) {
        continue
      }
      head.y -= NAME_ROOM
    }
    if actor.activity == .Away || !game.is_near_camera(rules, actor.hex) {
      continue
    }
    append(&shown, speech.who)
    words := string(speech.words[:])
    wide := min(BALLOON_LETTERS, letters)
    label_draw(frame, areas, head, words, LIGHT, side = .Above, letters = wide)
  }
}

package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private)
SPEECH_LETTERS :: 28
@(private = "file")
TALL_HEIGHT :: 2.85
@(private = "file")
DOOR_HEIGHT :: 2.5
@(private = "file")
REPLY_ROOM :: 3
@(private = "file")
DOOR_ASIDE :: 0.97
@(private = "file")
DOOR_AHEAD :: 0.5
@(private = "file")
DOOR_LIGHT :: [3]f32{0.35, 1.05, 1.15}
@(private = "file")
CART_LAMP_AHEAD :: 0.69
@(private = "file")
CART_LAMP_HEIGHT :: 1.7
@(private = "file")
CART_LIGHT :: [3]f32{1.5, 1.0, 0.5}
@(private = "file")
CART_CLIP :: "peddler_cart"

@(private = "file", rodata)
STRANGER_COLORS := #partial [game.Actor_Id]shared.Color {
  .Peddler = {0.95, 0.76, 0.46, 1},
  .Beggar  = {0.74, 0.86, 0.72, 1},
  .Sounder = {0.58, 0.86, 0.95, 1},
  .Doorman = {0.88, 0.76, 0.92, 1},
}

@(private)
figure_height :: proc(id: game.Actor_Id) -> f32 {
  #partial switch id {
  case .Sounder:
    return TALL_HEIGHT
  case .Doorman:
    return DOOR_HEIGHT
  }
  return FIGURE_HEIGHT
}

@(private)
door_facing :: proc(facing: game.Direction) -> game.Direction {
  return .South_East if facing <= .South_East else .South_West
}

@(private)
door_is_open :: proc(rules: ^game.State) -> bool {
  return rules.dialog.open && rules.dialog.topic == .Doorman_Waves
}

@(private)
door_light :: proc(c: ^Context, place: [2]f32, facing: game.Direction) {
  ahead := linalg.normalize(game.direction_step(facing))
  side := [2]f32{ahead.y, -ahead.x}
  at := place + side * DOOR_ASIDE + ahead * DOOR_AHEAD
  light(c, {at.x, 1, at.y}, 5, DOOR_LIGHT)
}

@(private)
cart_draw :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  cart := &rules.actors[.Cart]
  place := game.actor_place(cart)
  way := game.actor_place(&rules.actors[.Peddler]) - place
  if linalg.length2(way) < 0.01 {
    way = game.direction_step(cart.facing)
  }
  way = linalg.normalize(way)
  mesh := mesh_index(c, CART_CLIP)
  frames := mesh_frames(c, mesh)
  frame := 0
  if cart.activity in game.MOVING {
    frame = int(cart.stride) * frames / game.WALK_UNITS % frames
  }
  draw(
    c,
    mesh,
    {
      at = {place.x, 0, place.y},
      turn = {0, math.atan2(way.x, way.y), 0},
      frame = frame,
      id = actor_outline(.Cart),
    },
  )
  if c.day.lit > 0 {
    lamp := place + way * CART_LAMP_AHEAD
    light(c, {lamp.x, CART_LAMP_HEIGHT, lamp.y}, 4, CART_LIGHT * lamps * c.day.lit)
  }
}

@(private)
dialog_speak :: proc(
  rules: ^game.State,
  eye: ^Eye,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if !rules.dialog.open || eye.bent {
    return
  }
  who := game.topic_rule(rules.dialog.topic).who
  letters := int((shared.world_canvas(frame).x - LABEL_MARGIN) / GLYPH_EXTENT.x)
  label_draw(
    frame,
    areas,
    head_of(rules, eye, who),
    SPEECHES[language][rules.dialog.topic],
    STRANGER_COLORS[who],
    side = .Above,
    letters = min(SPEECH_LETTERS, letters),
  )
}

@(private)
meeting_speak :: proc(
  rules: ^game.State,
  eye: ^Eye,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if rules.pinned || eye.bent {
    return
  }
  meeting, line, who, ok := game.meeting_line(rules)
  if !ok || !game.is_near_camera(rules, rules.actors[who].hex) {
    return
  }
  text := MEETING_TEXTS[language][meeting][line]
  label_draw(frame, areas, head_of(rules, eye, who), text, STRANGER_COLORS[who], side = .Above)
}

@(private)
stranger_name :: proc(
  rules: ^game.State,
  eye: ^Eye,
  hover: Maybe(game.Hex),
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  hex, pointed := hover.?
  if !pointed || eye.bent || rules.fight.phase != .Quiet {
    return
  }
  who, ok := game.stranger_at(rules, hex)
  if !ok || (rules.dialog.open && game.topic_rule(rules.dialog.topic).who == who) {
    return
  }
  text := TEXTS[language][STRANGER_NAMES[who]]
  label_draw(frame, areas, head_of(rules, eye, who), text, STRANGER_COLORS[who], side = .Above)
}

reply_row :: proc(
  console: ^Console,
  rules: ^game.State,
  language: shared.Language,
) -> (
  row: int,
  ok: bool,
) {
  if !rules.dialog.open {
    return 0, false
  }
  boxes := reply_boxes(console, rules, language)
  for box, index in boxes {
    if console_points_at(console, box) {
      return index, true
    }
  }
  return 0, false
}

@(private)
replies_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  language: shared.Language,
  glass: ^Glass,
) {
  who := game.topic_rule(rules.dialog.topic).who
  glass_write(glass, TEXTS[language][STRANGER_NAMES[who]], STRANGER_COLORS[who])
  glass_line(glass)
  replies := game.dialog_replies(rules)
  boxes := reply_boxes(console, rules, language)
  for box, index in boxes {
    selected := index == rules.dialog.row
    if selected || console_points_at(console, box) {
      draw_box(glass.frame, box.position, box.size, MARK_COLOR)
    }
    rest := REPLY_TEXTS[language][replies[index]]
    lines := reply_lines(rest)
    top := math.floor((box.size.y - f32(lines) * GLASS_LINE) / 2) + 1
    at := box.position + {1, top}
    for line in next_line(&rest) {
      draw_text(glass.frame, line, at, ACCENT if selected else LIGHT)
      at.y += GLASS_LINE
    }
    glass.at.y = box.position.y + box.size.y + 1
  }
}

@(private = "file")
reply_boxes :: proc(
  console: ^Console,
  rules: ^game.State,
  language: shared.Language,
) -> (
  boxes: [dynamic; game.MOST_REPLIES]Box,
) {
  replies := game.dialog_replies(rules)
  corner := console.glass.position + {-1, GLASS_LINE + 5}
  for reply in replies {
    height := f32(reply_lines(REPLY_TEXTS[language][reply])) * GLASS_LINE + REPLY_ROOM
    if console.touch {
      height = max(height, MOST_TOUCH_ROW_HEIGHT)
    }
    append(&boxes, Box{corner, {GLASS_WIDTH + 2, height}})
    corner.y += height
  }
  return boxes
}

@(private = "file")
reply_lines :: proc(text: string) -> (count: int) {
  rest := text
  for _ in next_line(&rest) {
    count += 1
  }
  return count
}

@(private)
dialog_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  if rules.dialog.turns == state.turns {
    return
  }
  #partial switch rules.dialog.topic {
  case .Doorman_Knock:
    shared.frame_sound(frame, int(Sound.Knock), gain = 0.8)
  case .Doorman_Waves:
    shared.frame_sound(frame, int(Sound.Door_Sea), gain = 0.8)
  }
}

@(private)
dialog_events :: proc(state: ^State, rules: ^game.State) {
  gained := rules.save.facts - state.facts
  if .Button in gained {
    event_add(&state.events, .Got_Button)
  }
  if .Coat in gained {
    event_add(&state.events, .Got_Key)
  }
  if .Opened in gained {
    event_add(&state.events, .Saw_Water)
  }
}

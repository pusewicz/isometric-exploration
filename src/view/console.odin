package view

import "core:fmt"
import "core:math"
import "core:strings"
import "core:unicode/utf8"

import "../../build/atlas"
import "../game"
import "../protocol"
import "../shared"

GLASS_LINE :: 10
GLASS_ROOM :: 4
GLASS_WIDTH :: CONSOLE_GLASS[1] - CONSOLE_GLASS[0] - 2 * GLASS_ROOM
GLASS_LETTERS :: int(GLASS_WIDTH / GLYPH_EXTENT.x)
MARK_COLOR :: shared.Color{1, 1, 1, 0.14}
@(private = "file")
EVENT_BYTES :: protocol.NAME_BYTES + protocol.WORDS_BYTES + 32
@(private = "file")
INK :: shared.Color{0.15, 0.17, 0.24, 1}
@(private = "file")
NEEDLE_COLOR :: shared.Color{0.64, 0.20, 0.13, 1}
@(private = "file")
NEEDLE :: [2]int{-5, 21}
@(private = "file")
DIAL_LABEL_TOP :: 8
@(private = "file")
DIAL_NUMBER_TOP :: 17
@(private = "file")
OFF_COLOR :: shared.Color{0.62, 0.64, 0.70, 1}
@(private)
OFF_TEXT_COLOR :: shared.Color{0.55, 0.60, 0.66, 1}
@(private = "file")
LINE_COLOR :: shared.Color{LIGHT.r, LIGHT.g, LIGHT.b, 0.18}
@(private = "file")
LOG_COLOR :: shared.Color{0.62, 0.72, 0.76, 1}

@(private = "file")
CLOCK_HOUR :: 2
@(private = "file")
CLOCK_EDGE :: shared.Color{0.36, 0.55, 0.52, 0.7}
@(private = "file")
CLOCK_GROUND :: shared.Color{0.05, 0.07, 0.12, 1}
@(private = "file")
MOON_PLACE :: [2]f32{4, 3}
@(private = "file")
MOON_SIZE :: 9
@(private = "file")
MOON_LIT :: shared.Color{0.93, 0.92, 0.80, 1}
@(private = "file")
MOON_DARK :: shared.Color{0.17, 0.21, 0.31, 1}
@(private = "file", rodata)
MOON_WIDTHS := [MOON_SIZE]int{3, 7, 7, 9, 9, 9, 7, 7, 3}
@(private = "file", rodata)
MOOD_COLORS := [shared.Mood]shared.Color {
  .Day     = {0.90, 0.80, 0.52, 1},
  .Dusk    = {0.84, 0.42, 0.28, 1},
  .Night   = {0.24, 0.28, 0.48, 1},
  .Morning = {0.62, 0.76, 0.78, 1},
}

#assert(len(CONSOLE_LAMPS) == game.ACTION_POINTS)
#assert(len(CONSOLE_SHELLS) == game.FULL_SHELLS)
#assert(len(CONSOLE_BUTTONS) == len(Button))
#assert(
  shared.CANVAS_SMALLEST_TOUCH.y >=
  int(atlas.CONSOLE_TOP.size.y + atlas.CONSOLE_BOTTOM.size.y) + GLASS_ROOM + 2 * GLASS_LINE,
)

Button :: enum {
  Reload,
  End_Turn,
  Center,
  Turn,
  Clock,
  Primary,
  Menu,
  Full_Screen,
}

@(private = "file")
OPEN_FIRST_BUTTON :: Button.Clock
@(private = "file")
OPEN_BUTTON_ROOM :: 4

@(private = "file", rodata)
BUTTON_ACTIONS := [Button]Maybe(shared.Action) {
  .Reload      = .Reload,
  .End_Turn    = .End_Turn,
  .Center      = .Center,
  .Turn        = .Turn,
  .Clock       = nil,
  .Primary     = .Primary,
  .Menu        = .Menu,
  .Full_Screen = nil,
}

@(private = "file", rodata)
BUTTON_TEXTS := #partial [Button]Text {
  .Reload      = .Action_Reload,
  .End_Turn    = .Action_End_Turn,
  .Center      = .Action_Center,
  .Turn        = .Action_Turn,
  .Primary     = .Action_Primary,
  .Menu        = .Action_Menu,
  .Full_Screen = .Full_Screen,
}

@(private = "file")
Lamp :: enum {
  Lit,
  Spend,
  Dark,
}

@(private = "file", rodata)
LAMPS := [Lamp]Box {
  .Lit   = atlas.LAMP_LIT,
  .Spend = atlas.LAMP_SPEND,
  .Dark  = atlas.LAMP_DARK,
}

Console :: struct {
  box:          Box,
  glass:        Box,
  compact:      bool,
  open:         bool,
  touch:        bool,
  screen_fixed: bool,
  potato:       bool,
  health:       f32,
  pointer:      Maybe([2]f32),
  down:         bool,
  clicked:      bool,
}

Glass :: struct {
  frame:  ^shared.Frame,
  at:     [2]f32,
  bottom: f32,
}

console_take :: proc(
  frame: ^shared.Frame,
  rules: ^game.State,
  input: ^shared.View_Input,
  menu_open: bool,
) -> (
  console: Console,
) {
  layout := &frame.layout
  scale := f32(layout.scale)
  size := shared.picture_size(frame)
  console.box.position.x = f32(layout.world.x) / scale
  console.box.size = size - console.box.position
  if console.box.size.x <= 0 {
    return {}
  }
  console.compact = layout.canvas.y < shared.CANVAS_SMALLEST.y
  console.touch = input.touch
  console.screen_fixed = input.screen_fixed
  if input.pointer.inside {
    console.pointer = input.pointer.position / scale
    console.down = input.pointer.down
    console.clicked = input.pointer.clicked
  }
  console_arrange(&console, rules, menu_open)
  return console
}

console_arrange :: proc(console: ^Console, rules: ^game.State, menu_open: bool) {
  console.open = console.compact && (menu_open || panel_shows(console, rules) || rules.dialog.open)
  top := CONSOLE_LIP.size.y if console.open else atlas.CONSOLE_TOP.size.y
  bottom := atlas.CONSOLE_BOTTOM.size.y
  if console.open {
    bottom = CONSOLE_BOTTOM_LIP.size.y + open_buttons().size.y
  }
  console.glass = {
    console.box.position + {CONSOLE_GLASS[0] + GLASS_ROOM, top},
    {GLASS_WIDTH, console.box.size.y - top - bottom - GLASS_ROOM},
  }
}

@(private = "file")
open_buttons :: proc() -> Box {
  cut := CONSOLE_BUTTONS[int(OPEN_FIRST_BUTTON)].y - OPEN_BUTTON_ROOM
  return {atlas.CONSOLE_BOTTOM.position + {0, cut}, atlas.CONSOLE_BOTTOM.size - {0, cut}}
}

console_points_at :: proc(console: ^Console, box: Box) -> bool {
  place, ok := console.pointer.?
  return ok && box.size.x > 0 && boxes_overlap(box, {place, {}})
}

console_press :: proc(
  console: ^Console,
  rules: ^game.State,
  menu_open: bool,
) -> (
  pressed: Button,
  ok: bool,
) {
  if !console.clicked || console.box.size.x <= 0 {
    return {}, false
  }
  for button in Button {
    if console_points_at(console, button_box(console, button)) &&
       button_works(console, rules, button, menu_open) {
      return button, true
    }
  }
  return {}, false
}

@(private = "file")
button_says :: proc(rules: ^game.State, button: Button) -> bool {
  return button == .Reload && rules.online.role == .Client
}

@(private = "file")
button_key :: proc(rules: ^game.State, button: Button) -> Maybe(shared.Action) {
  return .Say if button_says(rules, button) else BUTTON_ACTIONS[button]
}

@(private = "file")
button_text :: proc(rules: ^game.State, button: Button) -> Text {
  return .Action_Say if button_says(rules, button) else BUTTON_TEXTS[button]
}

button_action :: proc(rules: ^game.State, button: Button) -> shared.Actions {
  action, ok := button_key(rules, button).?
  return {action} if ok else {}
}

console_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  input: ^shared.View_Input,
  offer: Maybe(game.Offer),
  menu_open: bool,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[language]
  body_draw(console, frame)
  if !console.open {
    dial_draw(console, rules, texts, frame)
    lamps_draw(console, rules, offer, texts, frame)
    shells_draw(console, rules, texts, frame)
  }
  for button in Button {
    box := button_box(console, button)
    if box.size.x <= 0 {
      continue
    }
    if button == .Clock {
      clock_draw(frame, box, rules)
      continue
    }
    works := button_works(console, rules, button, menu_open)
    down := works && console.down && console_points_at(console, box)
    piece := atlas.BUTTON_DOWN if down else atlas.BUTTON_UP
    piece_draw(frame, piece, box.position, shared.WHITE if works else OFF_COLOR)
    buffer: [2 * shared.PROMPT_LIMIT]u8
    name := ""
    if action, ok := button_key(rules, button).?; ok && !console.touch {
      name = prompt_fit(buffer[:], &input.prompts[action], box.size.x - 4)
    }
    button_label(frame, box, texts[button_text(rules, button)], name, works, down)
  }
}

glass_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  input: ^shared.View_Input,
  offer: Maybe(game.Offer),
  events: ^Events,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[language]
  glass := glass_take(console, frame)
  if panel_shows(console, rules) {
    panel_draw(console, rules, language, &glass)
    glass_line(&glass)
  }
  if rules.dialog.open {
    replies_draw(console, rules, language, &glass)
    glass_line(&glass)
  }
  chosen, _ := offer.?
  switch rules.fight.phase {
  case .Quiet:
    date := game.date_at(game.day_now(rules))
    month := texts[Text(int(Text.Month_January) + date.month - 1)]
    buffer: [16]u8
    text := fmt.bprintf(buffer[:], "%d %s", date.day, month)
    draw_right(frame, text, glass.at + {GLASS_WIDTH, 0}, LOG_COLOR)
    glass_write(&glass, texts[MOOD_TEXTS[game.time_mood(rules)]], ACCENT)
  case .Fighting:
    if rules.fight.turn == game.PLAYER {
      glass_write(&glass, texts[REFUSAL_TEXTS[chosen.refusal]], ACCENT)
    } else {
      glass_write(&glass, texts[.Raider_Turn], LIGHT)
    }
  case .Lost:
    glass_write(&glass, texts[.Raider_Turn], LIGHT)
  }
  if !console.compact {
    if !rules.panel || rules.fight.phase == .Fighting {
      hints_draw(rules, input, texts, &glass)
    }
    glass_line(&glass)
  }
  events_draw(events, texts, &glass)
}

glass_take :: proc(console: ^Console, frame: ^shared.Frame) -> Glass {
  return {
    frame = frame,
    at = console.glass.position,
    bottom = console.glass.position.y + console.glass.size.y,
  }
}

glass_write :: proc(glass: ^Glass, text: string, color: shared.Color) {
  rest := text
  for line in next_line(&rest) {
    if glass.at.y + GLYPH_EXTENT.y > glass.bottom {
      return
    }
    draw_text(glass.frame, line, glass.at, color)
    glass.at.y += GLASS_LINE
  }
}

glass_line :: proc(glass: ^Glass) {
  if glass.at.y + 1 > glass.bottom {
    return
  }
  draw_box(glass.frame, glass.at + {0, 1}, {GLASS_WIDTH, 1}, LINE_COLOR)
  glass.at.y += 5
}

next_line :: proc(rest: ^string, letters := GLASS_LETTERS) -> (line: string, ok: bool) {
  text := strings.trim_left_space(rest^)
  if text == "" {
    return "", false
  }
  if utf8.rune_count_in_string(text) <= letters {
    rest^ = ""
    return text, true
  }
  end := utf8.rune_offset(text, letters)
  if text[end] != ' ' {
    if space := strings.last_index_byte(text[:end], ' '); space > 0 {
      end = space
    }
  }
  rest^ = text[end:]
  return text[:end], true
}

@(private = "file")
hints_draw :: proc(
  rules: ^game.State,
  input: ^shared.View_Input,
  texts: ^[Text]string,
  glass: ^Glass,
) {
  if rules.fight.phase == .Fighting {
    if rules.fight.shots == 0 && rules.fight.turn == game.PLAYER {
      glass_write(glass, texts[.Touch_Fight if input.touch else .Fight_Hint], LIGHT)
    }
    return
  }
  if rules.fight.phase == .Lost {
    return
  }
  if input.touch {
    if rules.turning {
      glass_write(glass, texts[.Touch_Turn], LIGHT)
    }
    return
  }
  if rules.turning {
    glass_write(glass, texts[.Turn_Drag], LIGHT)
    hint_draw(glass, texts[.Turn_Around], &input.prompts[.Center])
    hint_draw(glass, texts[.Turn_Back], &input.prompts[.Turn])
    return
  }
  if input.device == .Gamepad {
    hint_draw(glass, texts[.Turn_Hint], &input.prompts[.Turn])
  }
  if rules.online.status.state == .Playing {
    says := Text.Say_Hint if input.device == .Gamepad else .Say_Hint_Enter
    hint_draw(glass, texts[says], &input.prompts[.Say])
  }
}

@(private = "file")
hint_draw :: proc(glass: ^Glass, text: string, prompt: ^shared.Prompt) {
  buffer: [128]u8
  mark := strings.index_rune(text, PROMPT_MARK)
  name_buffer: [2 * shared.PROMPT_LIMIT]u8
  name := prompt_fit(name_buffer[:], prompt, GLASS_WIDTH - 2 * GLYPH_EXTENT.x)
  line := fmt.bprintf(buffer[:], "%s[%s]%s", text[:mark], name, text[mark + 1:])
  glass_write(glass, line, LIGHT)
}

@(private = "file")
events_draw :: proc(events: ^Events, texts: ^[Text]string, glass: ^Glass) {
  bottom := glass.bottom
  count := min(events.count, len(events.entries))
  for age in 0 ..< count {
    event := events.entries[(events.count - 1 - age) % len(events.entries)]
    buffer: [EVENT_BYTES]u8
    text := texts[event.text]
    color := LIGHT if age == 0 else LOG_COLOR
    if len(event.words) > 0 {
      name := string(event.name[:]) if len(event.name) > 0 else text
      text = fmt.bprintf(buffer[:], "%s: %s", name, string(event.words[:]))
      color = NAME_COLOR
    } else if strings.contains(text, "%") {
      text = fmt.bprintf(buffer[:], text, event.value)
    }
    height: f32
    rest := text
    for _ in next_line(&rest) {
      height += GLASS_LINE
    }
    if bottom - height < glass.at.y {
      if age > 0 {
        return
      }
      height = math.floor((bottom - glass.at.y) / GLASS_LINE) * GLASS_LINE
    }
    bottom -= height
    line := Glass{glass.frame, {glass.at.x, bottom}, bottom + height}
    glass_write(&line, text, color)
  }
}

@(private = "file")
piece_part :: proc(piece, part: Box) -> Box {
  return {piece.position + part.position, part.size}
}

@(private = "file")
piece_draw :: proc(
  frame: ^shared.Frame,
  piece: Box,
  position: [2]f32,
  color := shared.Color{1, 1, 1, 1},
) {
  shared.frame_sprite(frame, {position, piece.size, piece.position, piece.size, color})
}

@(private = "file")
body_draw :: proc(console: ^Console, frame: ^shared.Frame) {
  at := console.box.position
  top := piece_part(atlas.CONSOLE_TOP, CONSOLE_LIP) if console.open else atlas.CONSOLE_TOP
  bottom := console.glass.position.y + console.glass.size.y + GLASS_ROOM
  piece_draw(frame, top, at)
  for start := top.size.y; start < bottom; start += atlas.CONSOLE_SEGMENT.size.y {
    segment := atlas.CONSOLE_SEGMENT
    segment.size.y = min(segment.size.y, bottom - start)
    piece_draw(frame, segment, at + {0, start})
  }
  if !console.open {
    piece_draw(frame, atlas.CONSOLE_BOTTOM, at + {0, bottom})
    return
  }
  piece_draw(frame, piece_part(atlas.CONSOLE_BOTTOM, CONSOLE_BOTTOM_LIP), at + {0, bottom})
  piece_draw(frame, open_buttons(), at + {0, bottom + CONSOLE_BOTTOM_LIP.size.y})
}

@(private = "file")
dial_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  texts: ^[Text]string,
  frame: ^shared.Frame,
) {
  center := console.box.position + CONSOLE_DIAL
  health := rules.actors[game.PLAYER].health
  part := console.health / f32(game.FULL_HEALTH[game.PLAYER])
  turn := math.to_radians(math.lerp(CONSOLE_SWEEP[0], CONSOLE_SWEEP[1], part))
  ahead := [2]f32{math.cos(turn), -math.sin(turn)}
  for step in NEEDLE[0] ..= NEEDLE[1] {
    place := ahead * f32(step)
    draw_box(
      frame,
      center + {math.floor(place.x + 0.5), math.floor(place.y + 0.5)},
      1,
      NEEDLE_COLOR,
    )
  }
  draw_box(frame, center - 1, 3, INK)
  label := texts[.Health]
  left := center.x - math.floor(text_width(label) / 2)
  draw_ink(frame, label, {left, center.y + DIAL_LABEL_TOP}, INK)
  buffer: [8]u8
  number := fmt.bprintf(buffer[:], "%d", health)
  left = center.x - math.floor(text_width(number) / 2)
  draw_ink(frame, number, {left, center.y + DIAL_NUMBER_TOP}, INK)
}

@(private = "file")
lamps_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  offer: Maybe(game.Offer),
  texts: ^[Text]string,
  frame: ^shared.Frame,
) {
  at := console.box.position
  draw_text(frame, texts[.Points], at + CONSOLE_POINTS_LABEL, LIGHT)
  fighting := rules.fight.phase == .Fighting && rules.fight.turn == game.PLAYER
  points := rules.fight.points if fighting else 0
  chosen, _ := offer.?
  cost := chosen.cost if chosen.refusal == .None else 0
  for place, index in CONSOLE_LAMPS {
    lamp := Lamp.Dark
    if index < points {
      lamp = .Spend if index >= points - cost else .Lit
    }
    piece_draw(frame, LAMPS[lamp], at + place)
  }
}

@(private = "file")
shells_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  texts: ^[Text]string,
  frame: ^shared.Frame,
) {
  at := console.box.position
  draw_text(frame, texts[.Shells], at + CONSOLE_SHELLS_LABEL, LIGHT)
  for place, index in CONSOLE_SHELLS {
    loaded := index < rules.actors[game.PLAYER].shells
    piece_draw(frame, atlas.SHELL_LOADED if loaded else atlas.SHELL_EMPTY, at + place)
  }
}

@(private)
button_box :: proc(console: ^Console, button: Button) -> Box {
  if console.open && button < OPEN_FIRST_BUTTON {
    return {}
  }
  top := console.box.size.y - atlas.CONSOLE_BOTTOM.size.y
  return {console.box.position + {0, top} + CONSOLE_BUTTONS[int(button)], atlas.BUTTON_UP.size}
}

@(private = "file")
button_works :: proc(
  console: ^Console,
  rules: ^game.State,
  button: Button,
  menu_open: bool,
) -> bool {
  #partial switch button {
  case .Clock:
    return false
  case .Menu:
    return true
  case .Full_Screen:
    return !console.screen_fixed
  }
  if menu_open {
    return false
  }
  if button_says(rules, button) {
    return rules.online.status.state == .Playing
  }
  #partial switch button {
  case .Reload:
    return game.fight_can_reload(rules, game.PLAYER)
  case .End_Turn:
    return game.fight_may_act(rules, game.PLAYER)
  case .Primary:
    return !rules.panel || panel_shows(console, rules)
  }
  return true
}

@(private = "file")
clock_draw :: proc(frame: ^shared.Frame, box: Box, rules: ^game.State) {
  draw_box(frame, box.position, box.size, CLOCK_EDGE)
  draw_box(frame, box.position + 1, box.size - 2, CLOCK_GROUND)
  time := game.time_of_day(rules)
  date := game.date_now(rules)
  minute := time * 60 / game.HOUR_TICKS
  buffer: [8]u8
  text := fmt.bprintf(buffer[:], "%02d:%02d", minute / 60, minute % 60)
  left := math.floor((box.size.x - text_width(text)) / 2)
  draw_text(frame, text, box.position + {left, 3}, LIGHT)
  moon_draw(frame, box.position + MOON_PLACE, game.moon_age(date))
  start := box.position + {math.floor((box.size.x - game.DAY_HOURS * CLOCK_HOUR) / 2), 15}
  for hour in 0 ..< game.DAY_HOURS {
    color := MOOD_COLORS[game.mood_at({hour * game.HOUR_TICKS, date})]
    draw_box(frame, start + {f32(hour) * CLOCK_HOUR, 0}, {CLOCK_HOUR, 3}, color)
  }
  mark := math.floor(f32(time) * CLOCK_HOUR / game.HOUR_TICKS)
  draw_box(frame, start + {mark - 1, -1}, {3, 5}, CLOCK_GROUND)
  draw_box(frame, start + {mark, -1}, {1, 5}, LIGHT)
}

@(private = "file")
moon_draw :: proc(frame: ^shared.Frame, position: [2]f32, age: f32) {
  edge := math.cos(age * math.TAU)
  for width, row in MOON_WIDTHS {
    half := f32(width) / 2
    start := position + {MOON_SIZE / 2.0 - half, f32(row)}
    draw_box(frame, start, {f32(width), 1}, MOON_DARK)
    dark := math.round((edge + 1) * half)
    lit := f32(width) - dark
    if age < 0.5 {
      start.x += dark
    }
    if lit > 0 {
      draw_box(frame, start, {lit, 1}, MOON_LIT)
    }
  }
}

@(private = "file")
button_label :: proc(frame: ^shared.Frame, box: Box, text, name: string, works, down: bool) {
  at := box.position + {0, 2 if down else 1}
  left := math.floor((box.size.x - text_width(text)) / 2)
  top: f32 = 2 if name != "" else 6
  draw_text(frame, text, at + {left, top}, LIGHT if works else OFF_TEXT_COLOR)
  if name != "" {
    left = math.floor((box.size.x - text_width(name)) / 2)
    draw_text(frame, name, at + {left, 11}, ACCENT if works else OFF_TEXT_COLOR)
  }
}

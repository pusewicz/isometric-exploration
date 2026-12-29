package view

import "core:fmt"
import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

HEADER_WIDTH :: STRIP_SIZE.x - 10
@(private = "file")
STRIP_SIZE :: [2]f32{124, 48}
@(private = "file")
STRIP_ROW :: 10
@(private = "file")
STRIP_VALUES :: 52
@(private = "file")
EDGE :: 4
@(private = "file")
PIP :: [2]f32{6, 6}
@(private = "file")
PIP_STEP :: 8
@(private = "file")
BAR_WIDTH :: 46
@(private = "file")
ACTION_ROW :: 13
@(private = "file")
RESULT_WAIT :: shared.TICKS_PER_SECOND / 5
@(private = "file")
RESULT_TICKS :: 3 * shared.TICKS_PER_SECOND / 2
@(private = "file")
FADE_WAIT :: shared.TICKS_PER_SECOND
@(private = "file")
FADE_OUT_TICKS :: shared.TICKS_PER_SECOND
@(private = "file")
FADE_IN_TICKS :: shared.TICKS_PER_SECOND / 2
@(private = "file")
HEALTH_COLOR :: shared.Color{0.86, 0.42, 0.30, 1}
@(private = "file")
SPENT_COLOR :: shared.Color{1, 1, 1, 0.16}
@(private = "file")
BACK_COLOR :: shared.Color{DARK.r, DARK.g, DARK.b, 0.86}
@(private = "file")
DIM_COLOR :: shared.Color{LIGHT.r, LIGHT.g, LIGHT.b, 0.45}

FIGHT_ACTIONS :: shared.Actions{.Reload, .End_Turn}

@(private = "file", rodata)
REFUSAL_TEXTS := [game.Refusal]Text {
  .None      = .Your_Turn,
  .Busy      = .Your_Turn,
  .Here      = .Your_Turn,
  .No_Way    = .No_Way,
  .No_Sight  = .No_Sight,
  .No_Shells = .No_Shells,
  .No_Points = .No_Points,
}

Areas :: [dynamic; 8]Box

interface_areas :: proc(
  rules: ^game.State,
  input: ^shared.View_Input,
  language: shared.Language,
  canvas: [2]f32,
) -> (
  areas: Areas,
) {
  if rules.panel {
    append(&areas, panel_box())
  }
  if rules.fight.phase == .Fighting {
    append(&areas, strip_box(canvas), actions_box(input, language, canvas))
  }
  return areas
}

fight_draw :: proc(
  rules: ^game.State,
  eye: ^Eye,
  hover: Maybe(game.Hex),
  areas: ^Areas,
  input: ^shared.View_Input,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[language]
  canvas := shared.picture_canvas(frame)
  fight := &rules.fight
  frame.stage.fade = fade_of(rules)
  if fight.phase == .Lost {
    draw_centered(frame, texts[.You_Fell], math.floor(canvas.y / 2) - 4, LIGHT)
    return
  }
  offer: Maybe(game.Offer)
  if hex, ok := hover.?; ok && game.fight_may_act(rules, game.PLAYER) {
    offer = game.fight_offer(rules, hex)
  }
  if fight.phase == .Fighting {
    frame.actions = FIGHT_ACTIONS
    strip_draw(rules, offer, texts, frame)
    actions_draw(rules, input, language, frame)
    if fight.shots == 0 && fight.turn == game.PLAYER {
      text := texts[.Fight_Hint]
      top := canvas.y - EDGE - STRIP_SIZE.y - 12
      draw_centered(frame, text, top, ACCENT)
      left := math.floor((canvas.x - text_width(text)) / 2)
      append(areas, Box{{left, top}, {text_width(text) + 1, GLYPH_EXTENT.y + 1}})
    }
  }
  if eye.bent {
    return
  }
  buffer: [48]u8
  result_buffer: [16]u8
  result := result_text(rules, texts, result_buffer[:])
  target := game.fight_enemy(fight.shot.shooter)
  if result != "" && (target == game.PLAYER || fight.phase != .Fighting) {
    label_draw(frame, areas, head_of(rules, eye, target), result, ACCENT)
  }
  if fight.phase != .Fighting {
    return
  }
  chosen, chosen_ok := offer.?
  if chosen_ok && chosen.kind == .Walk && chosen.refusal == .None {
    text := fmt.bprintf(buffer[:], texts[.Walk_Cost], chosen.cost)
    label_draw(frame, areas, input.pointer.position / eye.scale - {0, 4}, text, LIGHT)
  }
  text := ""
  if game.fight_may_act(rules, game.PLAYER) {
    shot := game.shot_offer(rules, game.PLAYER)
    text = fmt.bprintf(buffer[:], texts[.Chance], shot.chance)
    if chosen_ok && chosen.kind == .Shoot && chosen.refusal == .None {
      text = fmt.bprintf(buffer[:], texts[.Shot_Cost], shot.chance, shot.cost)
    }
  }
  color := LIGHT
  aimed := chosen_ok && chosen.kind == .Shoot && chosen.refusal == .None
  if result != "" && target == .Raider && !aimed {
    text = result
    color = ACCENT
  }
  health := f32(rules.actors[.Raider].health) / game.FULL_HEALTH
  label_draw(frame, areas, head_of(rules, eye, .Raider), text, color, health)
}

@(private = "file")
result_text :: proc(rules: ^game.State, texts: ^[Text]string, buffer: []u8) -> string {
  shot := &rules.fight.shot
  since := rules.tick - shot.tick
  if rules.fight.shots == 0 || since < RESULT_WAIT || since >= RESULT_TICKS {
    return ""
  }
  if !shot.hit {
    return texts[.Missed]
  }
  return fmt.bprintf(buffer, texts[.Damage], shot.damage)
}

@(private = "file")
fade_of :: proc(rules: ^game.State) -> f32 {
  fight := &rules.fight
  if fight.losses == 0 || fight.phase == .Quiet {
    return 1
  }
  since := f32(rules.tick - fight.lost_at)
  if fight.phase == .Lost {
    return 1 - clamp((since - FADE_WAIT) / FADE_OUT_TICKS, 0, 1)
  }
  return clamp((since - game.LOST_TICKS) / FADE_IN_TICKS, 0, 1)
}

@(private = "file")
strip_box :: proc(canvas: [2]f32) -> Box {
  return {{EDGE, canvas.y - EDGE - STRIP_SIZE.y}, STRIP_SIZE}
}

@(private = "file")
strip_draw :: proc(
  rules: ^game.State,
  offer: Maybe(game.Offer),
  texts: ^[Text]string,
  frame: ^shared.Frame,
) {
  box := strip_box(shared.picture_canvas(frame))
  player := &rules.actors[game.PLAYER]
  mine := rules.fight.turn == game.PLAYER
  chosen, _ := offer.?
  draw_box(frame, box.position, box.size, BACK_COLOR)
  at := box.position + 5
  if mine {
    draw_text(frame, texts[REFUSAL_TEXTS[chosen.refusal]], at, ACCENT)
  } else {
    draw_text(frame, texts[.Raider_Turn], at, LIGHT)
  }
  at.y += STRIP_ROW
  draw_text(frame, texts[.Health], at, LIGHT)
  bar_draw(
    frame,
    at + {STRIP_VALUES, 1},
    {BAR_WIDTH, PIP.y},
    f32(player.health) / game.FULL_HEALTH,
  )
  buffer: [8]u8
  number := fmt.bprintf(buffer[:], "%d", player.health)
  draw_right(frame, number, {box.position.x + box.size.x - 5, at.y}, LIGHT)
  at.y += STRIP_ROW
  draw_text(frame, texts[.Points], at, LIGHT)
  points := rules.fight.points if mine else 0
  cost := chosen.cost if chosen.refusal == .None else 0
  for index in 0 ..< game.ACTION_POINTS {
    color := SPENT_COLOR
    if index < points {
      color = ACCENT if index >= points - cost else LIGHT
    }
    draw_box(frame, at + {STRIP_VALUES + f32(index * PIP_STEP), 1}, PIP, color)
  }
  at.y += STRIP_ROW
  draw_text(frame, texts[.Shells], at, LIGHT)
  for index in 0 ..< game.FULL_SHELLS {
    color := HEALTH_COLOR if index < player.shells else SPENT_COLOR
    draw_box(frame, at + {STRIP_VALUES + f32(index * PIP_STEP), 1}, PIP, color)
  }
}

@(private = "file")
actions_box :: proc(input: ^shared.View_Input, language: shared.Language, canvas: [2]f32) -> Box {
  texts := &TEXTS[language]
  reload := prompt_width(&input.prompts[.Reload]) + text_width(texts[.Action_Reload])
  end := prompt_width(&input.prompts[.End_Turn]) + text_width(texts[.Action_End_Turn])
  size := [2]f32{max(reload, end) + GLYPH_EXTENT.x + 4, 2 * ACTION_ROW + 2}
  return {canvas - EDGE - size, size}
}

@(private = "file")
actions_draw :: proc(
  rules: ^game.State,
  input: ^shared.View_Input,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[language]
  box := actions_box(input, language, shared.picture_canvas(frame))
  draw_box(frame, box.position, box.size, BACK_COLOR)
  right := box.position.x + box.size.x - 2
  top := box.position.y + 2
  reload := game.fight_can_reload(rules, game.PLAYER)
  end := game.fight_may_act(rules, game.PLAYER)
  action_draw(frame, &input.prompts[.Reload], texts[.Action_Reload], {right, top}, reload)
  top += ACTION_ROW
  action_draw(frame, &input.prompts[.End_Turn], texts[.Action_End_Turn], {right, top}, end)
}

@(private = "file")
action_draw :: proc(
  frame: ^shared.Frame,
  prompt: ^shared.Prompt,
  text: string,
  right: [2]f32,
  possible: bool,
) {
  left := right.x - text_width(text)
  draw_text(frame, text, {left, right.y + 1}, LIGHT if possible else DIM_COLOR)
  draw_prompt(frame, prompt, {left - GLYPH_EXTENT.x - prompt_width(prompt), right.y})
}

@(private = "file")
head_of :: proc(rules: ^game.State, eye: ^Eye, id: game.Actor_Id) -> [2]f32 {
  place := game.actor_place(&rules.actors[id])
  return eye_canvas(eye, {place.x, FIGURE_HEIGHT, place.y})
}

@(private = "file")
bar_draw :: proc(frame: ^shared.Frame, position, size: [2]f32, part: f32) {
  draw_box(frame, position, size, SPENT_COLOR)
  if part > 0 {
    draw_box(frame, position, {math.ceil(size.x * part), size.y}, HEALTH_COLOR)
  }
}

@(private = "file")
label_draw :: proc(
  frame: ^shared.Frame,
  areas: ^Areas,
  anchor: [2]f32,
  text: string,
  color: shared.Color,
  health: Maybe(f32) = nil,
) {
  part, barred := health.?
  size := [2]f32{text_width(text) + 5, 0}
  if text != "" {
    size.y += GLYPH_EXTENT.y + 3
  }
  if barred {
    size.x = max(size.x, 28)
    size.y += 4
  }
  position, ok := label_place(areas, shared.picture_canvas(frame), anchor, size)
  if !ok {
    return
  }
  append(areas, Box{position, size})
  draw_box(frame, position, size, BACK_COLOR)
  if text != "" {
    left := math.floor((size.x - text_width(text)) / 2)
    draw_text(frame, text, position + {left, 2}, color)
  }
  if barred {
    bar_draw(frame, position + {2, size.y - 3}, {size.x - 4, 2}, part)
  }
}

@(private = "file")
label_place :: proc(areas: ^Areas, canvas, anchor, size: [2]f32) -> (position: [2]f32, ok: bool) {
  above := anchor - {size.x / 2, size.y}
  ways := [?][2]f32 {
    {},
    {0, -size.y - 1},
    {size.x / 2 + 12, size.y},
    {-size.x / 2 - 12, size.y},
    {0, size.y + 24},
  }
  places: for way in ways {
    position = linalg.floor(linalg.clamp(above + way, [2]f32{2, 2}, canvas - size - 2))
    for area in areas {
      if boxes_overlap(area, {position, size}) {
        continue places
      }
    }
    return position, true
  }
  return {}, false
}

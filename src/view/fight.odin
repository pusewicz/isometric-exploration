package view

import "core:fmt"
import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
ABOVE_STEP :: 8
@(private = "file")
LABEL_ROOM :: 5
@(private)
LABEL_HEIGHT :: GLYPH_EXTENT.y + 3
@(private)
LABEL_MARGIN :: LABEL_ROOM + 2 * LABEL_EDGE
@(private = "file")
LABEL_LINES :: 8
@(private = "file")
LABEL_LINE :: 10
@(private = "file")
LABEL_EDGE :: 2
@(private = "file")
RESULT_WAIT :: 2
@(private = "file")
RESULT_TICKS :: 5 * shared.TICKS_PER_SECOND / 4
@(private = "file")
RESULT_POP :: 7
@(private = "file")
RESULT_RISE :: 16
@(private = "file")
HURT_COLOR :: shared.Color{0.98, 0.36, 0.24, 1}
@(private = "file")
TRAIL_COLOR :: shared.Color{0.98, 0.94, 0.82, 1}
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
@(private)
BACK_COLOR :: shared.Color{DARK.r, DARK.g, DARK.b, 0.86}

@(rodata)
REFUSAL_TEXTS := [game.Refusal]Text {
  .None      = .Your_Turn,
  .Busy      = .Your_Turn,
  .Here      = .Your_Turn,
  .No_Way    = .No_Way,
  .No_Sight  = .No_Sight,
  .No_Shells = .No_Shells,
  .No_Points = .No_Points,
}

Areas :: [dynamic; 16 + MAX_BALLOONS + MAX_NAMES]Box

Label_Side :: enum {
  Around,
  Above,
}

fight_draw :: proc(
  feel: ^Feel,
  rules: ^game.State,
  eye: ^Eye,
  offer: Maybe(game.Offer),
  areas: ^Areas,
  input: ^shared.View_Input,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[language]
  canvas := shared.world_canvas(frame)
  fight := &rules.fight
  frame.stage.fade = fade_of(rules)
  if fight.phase == .Lost {
    text := texts[.You_Fell]
    scale := big_scale(text, canvas.x, 3)
    size := [2]f32{text_width(text), GLYPH_EXTENT.y} * scale
    draw_big(frame, text, linalg.floor((canvas - size) / 2), scale, HURT_COLOR)
    return
  }
  if eye.bent {
    return
  }
  buffer: [48]u8
  result_buffer: [16]u8
  result := result_text(rules, texts, result_buffer[:])
  defer if result != "" && feel.cinema.blend < 1 {
    result_draw(rules, eye, areas, result, 1 - feel.cinema.blend, frame)
  }
  if fight.phase != .Fighting || feel.cinema.on {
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
  health := f32(rules.actors[.Raider].health) / f32(game.FULL_HEALTH[.Raider])
  trail := feel.health[.Raider] / f32(game.FULL_HEALTH[.Raider])
  label_draw(frame, areas, head_of(rules, eye, .Raider), text, color, health, trail = trail)
}

@(private = "file")
result_draw :: proc(
  rules: ^game.State,
  eye: ^Eye,
  areas: ^Areas,
  text: string,
  shown: f32,
  frame: ^shared.Frame,
) {
  shot := &rules.fight.shot
  target := game.fight_enemy(shot.shooter)
  canvas := shared.world_canvas(frame)
  since := f32(rules.tick - shot.tick) - RESULT_WAIT
  scale: f32 = 1
  if shot.hit {
    scale = 3 if since < RESULT_POP || shot_kills(rules) else 2
  }
  size := [2]f32{text_width(text), GLYPH_EXTENT.y} * scale
  part := since / (RESULT_TICKS - RESULT_WAIT)
  rise := math.floor(RESULT_RISE * (1 - (1 - part) * (1 - part)))
  position, ok := label_place(areas, canvas, head_of(rules, eye, target), size + scale, .Above)
  if !ok {
    return
  }
  rising: for step in 0 ..< int(min(rise, position.y - LABEL_EDGE)) {
    for area in areas {
      if boxes_overlap(area, {position - {0, f32(step + 1)}, size + scale}) {
        rise = f32(step)
        break rising
      }
    }
  }
  position.y = max(position.y - rise, LABEL_EDGE)
  color := LIGHT
  if shot.hit {
    color = HURT_COLOR if target == game.PLAYER else ACCENT
  }
  color.a = shown * (1 - math.smoothstep(f32(0.7), 1, part))
  append(areas, Box{position, size + scale})
  draw_big(frame, text, position, scale, color)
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

@(private)
head_of :: proc(rules: ^game.State, eye: ^Eye, id: game.Actor_Id) -> [2]f32 {
  place := person_place(rules, id)
  return eye_canvas(eye, {place.x, figure_height(id), place.y})
}

@(private = "file")
bar_draw :: proc(frame: ^shared.Frame, position, size: [2]f32, part, trail: f32) {
  draw_box(frame, position, size, SPENT_COLOR)
  if trail > part {
    draw_box(frame, position, {math.ceil(size.x * trail), size.y}, TRAIL_COLOR)
  }
  if part > 0 {
    draw_box(frame, position, {math.ceil(size.x * part), size.y}, HEALTH_COLOR)
  }
}

@(private)
label_draw :: proc(
  frame: ^shared.Frame,
  areas: ^Areas,
  anchor: [2]f32,
  text: string,
  color: shared.Color,
  health: Maybe(f32) = nil,
  side := Label_Side.Around,
  letters := 0,
  trail: f32 = 0,
) {
  part, barred := health.?
  canvas := shared.world_canvas(frame)
  lines: [dynamic; LABEL_LINES]string
  if letters > 0 {
    rest := text
    for line in next_line(&rest, letters) {
      append(&lines, line)
    }
  } else if text_width(text) > canvas.x - LABEL_MARGIN {
    first, second := text_halves(text)
    append(&lines, first)
    if second != "" {
      append(&lines, second)
    }
  } else if text != "" {
    append(&lines, text)
  }
  size := [2]f32{LABEL_ROOM, 0}
  for line in lines {
    size.x = max(size.x, text_width(line) + LABEL_ROOM)
  }
  if len(lines) > 0 {
    size.y = LABEL_HEIGHT + f32(len(lines) - 1) * LABEL_LINE
  }
  if barred {
    size.x = max(size.x, 36)
    size.y += 5
  }
  position, ok := label_place(areas, canvas, anchor, size, side)
  if !ok {
    return
  }
  append(areas, Box{position, size})
  draw_box(frame, position, size, BACK_COLOR)
  for line, index in lines {
    left := math.floor((size.x - text_width(line)) / 2)
    draw_text(frame, line, position + {left, 2 + f32(index) * LABEL_LINE}, color)
  }
  if barred {
    bar_draw(frame, position + {2, size.y - 4}, {size.x - 4, 3}, part, trail)
  }
}

@(private = "file")
label_place :: proc(
  areas: ^Areas,
  canvas, anchor, size: [2]f32,
  side: Label_Side,
) -> (
  position: [2]f32,
  ok: bool,
) {
  above := anchor - {size.x / 2, size.y}
  ways := [?][2]f32 {
    {},
    {0, -size.y - 1},
    {size.x / 2 + 12, size.y},
    {-size.x / 2 - 12, size.y},
    {0, size.y + 24},
  }
  if side == .Above {
    for &way, step in ways {
      way = {0, -f32(step) * ABOVE_STEP}
    }
  }
  places: for way in ways {
    position = linalg.floor(
      linalg.clamp(above + way, [2]f32{LABEL_EDGE, LABEL_EDGE}, canvas - size - LABEL_EDGE),
    )
    for area in areas {
      if boxes_overlap(area, {position, size}) {
        continue places
      }
    }
    return position, true
  }
  return {}, false
}

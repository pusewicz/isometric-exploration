package view

import "core:fmt"

import "../game"
import "../shared"

@(private = "file", rodata)
ROW_TEXTS := [game.Row]Text {
  .Mood        = .Row_Mood,
  .Palette     = .Row_Palette,
  .Dither      = .Row_Dither,
  .Rate        = .Row_Rate,
  .Resolution  = .Row_Resolution,
  .Shadows     = .Row_Shadows,
  .Occlusion   = .Row_Occlusion,
  .See_Through = .Row_See_Through,
  .Turn        = .Row_Turn,
  .Raider      = .Row_Raider,
}

@(rodata)
MOOD_TEXTS := [shared.Mood]Text {
  .Day     = .Mood_Day,
  .Dusk    = .Mood_Dusk,
  .Night   = .Mood_Night,
  .Morning = .Mood_Morning,
}

@(private = "file", rodata)
RESOLUTION_TEXTS := [shared.Resolution]Text {
  .Normal = .Resolution_Normal,
  .Fine   = .Resolution_Fine,
  .Coarse = .Resolution_Coarse,
}

panel_row :: proc(console: ^Console, rules: ^game.State) -> (pointed: game.Row, ok: bool) {
  if !rules.panel {
    return {}, false
  }
  for row in game.Row {
    if console_points_at(console, row_box(console.glass.position, row)) {
      return row, true
    }
  }
  return {}, false
}

panel_draw :: proc(
  console: ^Console,
  rules: ^game.State,
  language: shared.Language,
  glass: ^Glass,
) {
  texts := &TEXTS[language]
  for row in game.Row {
    box := row_box(glass.at, row)
    selected := row == rules.row
    if selected || console_points_at(console, box) {
      draw_box(glass.frame, box.position, box.size, MARK_COLOR)
    }
    color := ACCENT if selected else LIGHT
    buffer: [32]u8
    draw_text(glass.frame, texts[ROW_TEXTS[row]], box.position + 1, color)
    value := row_value(rules, row, language, buffer[:])
    draw_right(glass.frame, value, box.position + {box.size.x - 1, 1}, color)
  }
  glass.at.y += f32(len(game.Row)) * GLASS_LINE
}

@(private = "file")
row_box :: proc(corner: [2]f32, row: game.Row) -> Box {
  return {corner + {-1, f32(row) * GLASS_LINE - 1}, {GLASS_WIDTH + 2, GLASS_LINE}}
}

@(private = "file")
row_value :: proc(
  rules: ^game.State,
  row: game.Row,
  language: shared.Language,
  buffer: []u8,
) -> string {
  texts := &TEXTS[language]
  switch row {
  case .Mood:
    return texts[MOOD_TEXTS[rules.mood]]
  case .Palette:
    if rules.palette == .Off {
      return texts[.Palette_Off]
    }
    return fmt.bprintf(buffer, "%d", palette_size(rules.palette))
  case .Rate:
    return fmt.bprintf(buffer, "%d", shared.RATES[rules.rate])
  case .Resolution:
    return texts[RESOLUTION_TEXTS[rules.resolution]]
  case .Dither, .Shadows, .Occlusion, .See_Through:
    return texts[.On if game.row_feature(row) in rules.features else .Off]
  case .Turn:
    return texts[.On if rules.turning else .Off]
  case .Raider:
    return texts[.On if rules.fight.on else .Off]
  }
  return ""
}

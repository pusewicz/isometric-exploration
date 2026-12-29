package view

import "core:fmt"

import "../game"
import "../shared"

@(private = "file")
PANEL_ROW :: 9
@(private = "file")
PANEL_WIDTH :: 190
@(private = "file")
HINT_TICKS :: 6 * shared.TICKS_PER_SECOND

@(private = "file", rodata)
ROW_TEXTS := [game.Row]Text {
  .Mood        = .Row_Mood,
  .Weather     = .Row_Weather,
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

@(private = "file", rodata)
MOOD_TEXTS := [shared.Mood]Text {
  .Day     = .Mood_Day,
  .Dusk    = .Mood_Dusk,
  .Night   = .Mood_Night,
  .Morning = .Mood_Morning,
}

@(private = "file", rodata)
WEATHER_TEXTS := [shared.Weather_Choice]Text {
  .Automatic = .Weather_Automatic,
  .Clear     = .Weather_Clear,
  .Overcast  = .Weather_Overcast,
  .Rain      = .Weather_Rain,
  .Storm     = .Weather_Storm,
}

@(private = "file", rodata)
RESOLUTION_TEXTS := [shared.Resolution]Text {
  .Normal = .Resolution_Normal,
  .Fine   = .Resolution_Fine,
  .Coarse = .Resolution_Coarse,
}

panel_box :: proc() -> Box {
  return {{4, 4}, {PANEL_WIDTH, f32(len(game.Row)) * PANEL_ROW + 8}}
}

panel_draw :: proc(
  rules: ^game.State,
  input: ^shared.View_Input,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  if rules.panel {
    draw_rows(rules, language, frame)
  } else if rules.fight.phase != .Quiet {
    return
  } else if !rules.pinned && rules.turning && rules.tick < rules.turn_hint_until {
    texts := &TEXTS[language]
    canvas := shared.picture_canvas(frame)
    draw_centered(frame, texts[.Turn_Drag], canvas.y - 38, ACCENT)
    draw_hint(frame, texts[.Turn_Around], &input.prompts[.Center], canvas.y - 26)
    draw_hint(frame, texts[.Turn_Back], &input.prompts[.Turn], canvas.y - 14)
  } else if !rules.pinned && !rules.turning && rules.tick < HINT_TICKS {
    texts := &TEXTS[language]
    canvas := shared.picture_canvas(frame)
    draw_centered(frame, texts[.Walk_Hint], canvas.y - 38, ACCENT)
    if input.device == .Gamepad {
      draw_hint(frame, texts[.Turn_Hint], &input.prompts[.Turn], canvas.y - 26)
    } else {
      draw_centered(frame, texts[.Turn_Mouse], canvas.y - 26, LIGHT)
    }
    draw_hint(frame, texts[.Panel_Hint], &input.prompts[.Primary], canvas.y - 14)
  }
}

@(private = "file")
draw_rows :: proc(rules: ^game.State, language: shared.Language, frame: ^shared.Frame) {
  texts := &TEXTS[language]
  box := panel_box()
  corner, size := box.position, box.size
  shade := DARK
  shade.a = 0.86
  draw_box(frame, corner, size, shade)
  for row in game.Row {
    top := corner.y + 5 + f32(row) * PANEL_ROW
    selected := row == rules.row
    if selected {
      draw_box(frame, {corner.x + 2, top - 1}, {size.x - 4, PANEL_ROW}, {1, 1, 1, 0.14})
    }
    color := ACCENT if selected else LIGHT
    buffer: [32]u8
    draw_text(frame, texts[ROW_TEXTS[row]], {corner.x + 5, top}, color)
    draw_right(
      frame,
      row_value(rules, row, language, buffer[:]),
      {corner.x + size.x - 6, top},
      color,
    )
  }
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
  case .Weather:
    return texts[WEATHER_TEXTS[rules.sky.choice]]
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

package view

import "core:fmt"
import "core:math"

import "../game"
import "../shared"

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

@(rodata)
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

@(private = "file")
STATUS_ROOM :: GLASS_LINE + 5

panel_shows :: proc(console: ^Console, rules: ^game.State) -> bool {
  return rules.panel && !(console.compact && rules.fight.phase == .Fighting)
}

panel_row :: proc(console: ^Console, rules: ^game.State) -> (pointed: game.Row, ok: bool) {
  if !panel_shows(console, rules) {
    return {}, false
  }
  for row in game.Row {
    if console_points_at(console, row_box(console, row)) {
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
    box := row_box(console, row)
    selected := row == rules.row
    if selected || console_points_at(console, box) {
      draw_box(glass.frame, box.position, box.size, MARK_COLOR)
    }
    top := math.floor((box.size.y - GLYPH_EXTENT.y) / 2)
    color := ACCENT if selected else LIGHT
    if !game.row_works(rules, row) {
      color = OFF_TEXT_COLOR
    }
    buffer: [32]u8
    draw_text(glass.frame, texts[ROW_TEXTS[row]], box.position + {1, top}, color)
    value := row_value(rules, row, language, buffer[:])
    draw_right(glass.frame, value, box.position + {box.size.x - 1, top}, color)
  }
  glass.at.y += f32(len(game.Row)) * row_box(console, {}).size.y
}

@(private = "file")
row_box :: proc(console: ^Console, row: game.Row) -> Box {
  height: f32 = GLASS_LINE
  if console.touch {
    room := (console.glass.size.y - STATUS_ROOM) / f32(len(game.Row))
    height = clamp(math.floor(room), GLASS_LINE, MOST_TOUCH_ROW_HEIGHT)
  }
  corner := console.glass.position + {-1, f32(row) * height - 1}
  return {corner, {GLASS_WIDTH + 2, height}}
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

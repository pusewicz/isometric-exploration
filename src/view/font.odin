package view

import "core:fmt"
import "core:math"
import "core:unicode/utf8"

import "../../build/atlas"
import "../shared"

GLYPH_EXTENT :: [2]f32{6, 8}
GLYPH_COLUMNS :: 16
FONT_FIRST :: ' '
FONT_LAST :: '~'
FONT_EXTRA :: "äöüÄÖÜß×○□△ąćęłńóśźżĄĆĘŁŃÓŚŹŻ"
PROMPT_HEIGHT :: 9
PROMPT_ROOM :: 5
@(private = "file")
SHADE :: shared.Color{0.06, 0.07, 0.12, 1}

font_glyph :: proc(letter: rune) -> (glyph: int, ok: bool) {
  if letter >= FONT_FIRST && letter <= FONT_LAST {
    return int(letter - FONT_FIRST), true
  }
  index := int(FONT_LAST - FONT_FIRST) + 1
  for extra in FONT_EXTRA {
    if extra == letter {
      return index, true
    }
    index += 1
  }
  return 0, false
}

font_has :: proc(text: string) -> bool {
  for letter in text {
    if _, ok := font_glyph(letter); !ok {
      return false
    }
  }
  return true
}

text_width :: proc(text: string) -> f32 {
  return f32(utf8.rune_count_in_string(text)) * GLYPH_EXTENT.x
}

text_halves :: proc(text: string) -> (first, second: string) {
  middle := len(text) / 2
  split := -1
  for letter, index in text {
    if letter == ' ' && (split < 0 || abs(index - middle) < abs(split - middle)) {
      split = index
    }
  }
  if split < 0 {
    return text, ""
  }
  return text[:split], text[split + 1:]
}

big_scale :: proc(text: string, room: f32, most: f32) -> f32 {
  return clamp(math.floor((room - 4) / text_width(text)), 1, most)
}

draw_big :: proc(
  frame: ^shared.Frame,
  text: string,
  position: [2]f32,
  scale: f32,
  color: shared.Color,
) {
  draw_glyphs(frame, text, position + scale, {SHADE.r, SHADE.g, SHADE.b, color.a}, scale)
  draw_glyphs(frame, text, position, color, scale)
}

draw_ink :: proc(frame: ^shared.Frame, text: string, position: [2]f32, color: shared.Color) {
  draw_glyphs(frame, text, position, color)
}

draw_text :: proc(frame: ^shared.Frame, text: string, position: [2]f32, color: shared.Color) {
  draw_glyphs(frame, text, position + 1, SHADE)
  draw_glyphs(frame, text, position, color)
}

prompt_text :: proc(prompt: ^shared.Prompt) -> string {
  name := string(prompt.name[:])
  return name if len(name) > 0 && font_has(name) else string(prompt.position_name[:])
}

prompt_fit :: proc(buffer: []u8, prompt: ^shared.Prompt, width: f32) -> string {
  name := prompt_text(prompt)
  letters := int(width / GLYPH_EXTENT.x)
  if utf8.rune_count_in_string(name) <= letters {
    return name
  }
  if letters < 2 {
    return ""
  }
  return fmt.bprintf(buffer, "%s.", name[:utf8.rune_offset(name, letters - 1)])
}

prompt_width :: proc(text: string) -> f32 {
  return text_width(text) + PROMPT_ROOM
}

draw_prompt :: proc(frame: ^shared.Frame, text: string, position: [2]f32) {
  size := [2]f32{prompt_width(text), PROMPT_HEIGHT}
  draw_box(frame, position + {1, 0}, size - {2, 0}, SHADE)
  draw_box(frame, position + {0, 1}, size - {0, 2}, SHADE)
  draw_box(frame, position + 1, size - 2, LIGHT)
  draw_glyphs(frame, text, position + {3, 1}, SHADE)
}

draw_centered :: proc(frame: ^shared.Frame, text: string, top: f32, color: shared.Color) {
  left := math.floor((shared.world_canvas(&frame.picture).x - text_width(text)) / 2)
  draw_text(frame, text, {left, top}, color)
}

draw_right :: proc(frame: ^shared.Frame, text: string, right: [2]f32, color: shared.Color) {
  draw_text(frame, text, {right.x - text_width(text), right.y}, color)
}

@(private = "file")
draw_glyphs :: proc(
  frame: ^shared.Frame,
  text: string,
  position: [2]f32,
  color: shared.Color,
  scale: f32 = 1,
) {
  left := position.x
  for letter in text {
    glyph, ok := font_glyph(letter)
    if !ok {
      glyph, _ = font_glyph('?')
    }
    cell := [2]f32{f32(glyph % GLYPH_COLUMNS), f32(glyph / GLYPH_COLUMNS)}
    source := atlas.FONT.position + cell * GLYPH_EXTENT
    size := GLYPH_EXTENT * scale
    shared.frame_sprite(frame, {{left, position.y}, size, source, GLYPH_EXTENT, color})
    left += size.x
  }
}

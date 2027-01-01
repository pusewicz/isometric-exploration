#+build !js
#+build !freestanding
package view

import "core:fmt"
import "core:image/png"
import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"

import "../../build/atlas"
import "../game"
import "../shared"

@(private = "file")
Scene :: struct {
  name:    string,
  prepare: proc(fixture: ^Fixture),
}
@(private = "file", rodata)
SCENES := [?]Scene{{"start", proc(fixture: ^Fixture) {}}, {"open panel", proc(fixture: ^Fixture) {
      fixture.rules.panel = true
    }}, {"fight", proc(fixture: ^Fixture) {
      fixture_fight(fixture)
    }}, {"fight with an open panel", proc(fixture: ^Fixture) {
      fixture_fight(fixture)
      fixture.rules.panel = true
    }}, {"turn of the raider", proc(fixture: ^Fixture) {
      fixture_fight(fixture)
      fixture.rules.fight.turn = .Raider
    }}, {"defeat", proc(fixture: ^Fixture) {
      fixture_fight(fixture)
      fixture.rules.fight.phase = .Lost
      fixture.rules.fight.losses = 1
      fixture.rules.fight.lost_at = fixture.rules.tick
    }}}

@(private = "file")
OUTPUTS :: [?][2]int {
  shared.CANVAS_SMALLEST,
  {1000, 700},
  {1280, 720},
  {1280, 800},
  {2000, 1400},
  {2560, 1440},
  {3840, 2160},
  {7680, 3240},
}
@(private = "file", rodata)
TOUCH_OUTPUTS := [?]struct {
  output:  [2]int,
  density: f32,
} {
  {{2868, 991}, 3},
  {{2682, 1320}, 3},
  {{2556, 870}, 3},
  {{1334, 640}, 2},
  {{1320, 2400}, 3},
  {{2360, 1640}, 2},
}
@(private = "file")
SMALLEST_TEXT_POINTS :: 8
@(private = "file")
ROUNDING :: 0.01

@(private = "file")
Text_Box :: struct {
  using box: Box,
  source:    [2]f32,
  color:     shared.Color,
}

@(private = "file")
box_contains :: proc(outer, inner: Box) -> bool {
  low := inner.position - outer.position
  high := outer.position + outer.size - inner.position - inner.size
  return min(low.x, low.y, high.x, high.y) >= -ROUNDING
}

@(private = "file")
is_near :: proc(a, b: [2]f32) -> bool {
  return max(abs(a.x - b.x), abs(a.y - b.y)) < ROUNDING
}

@(private)
is_glyph :: proc(sprite: shared.Sprite) -> bool {
  return sprite.extent == GLYPH_EXTENT && box_contains(atlas.FONT, {sprite.source, sprite.extent})
}

@(private = "file")
glyph_scale :: proc(sprite: shared.Sprite) -> f32 {
  return sprite.size.y / GLYPH_EXTENT.y
}

@(private = "file")
is_shadow :: proc(sprites: []shared.Sprite, index, length: int) -> bool {
  next := index + length
  return(
    next < len(sprites) &&
    is_glyph(sprites[next]) &&
    sprites[next].source == sprites[index].source &&
    is_near(sprites[next].position, sprites[index].position - glyph_scale(sprites[index])) \
  )
}

@(private = "file")
text_boxes :: proc(sprites: []shared.Sprite) -> (boxes: []Text_Box, hidden: Maybe(Box)) {
  texts := make([dynamic]Text_Box, context.temp_allocator)
  for index := 0; index < len(sprites); {
    first := sprites[index]
    if !is_glyph(first) {
      if first.color.a == 1 {
        cover := Box{first.position, first.size}
        #reverse for text, position in texts {
          if first.source != solid_source() || !boxes_overlap(cover, text) {
            continue
          }
          if !box_contains(cover, text) {
            return texts[:], text.box
          }
          ordered_remove(&texts, position)
        }
      }
      index += 1
      continue
    }
    length := 1
    for index + length < len(sprites) {
      next := sprites[index + length]
      offset := [2]f32{f32(length) * first.size.x, 0}
      if !is_glyph(next) ||
         next.size != first.size ||
         next.color != first.color ||
         !is_near(next.position, first.position + offset) {
        break
      }
      length += 1
    }
    if !is_shadow(sprites, index, length) {
      size := [2]f32{f32(length) * first.size.x, first.size.y}
      append(&texts, Text_Box{{first.position, size}, first.source, first.color})
    }
    index += length
  }
  return texts[:], nil
}

@(private)
layout_fault :: proc(picture: ^shared.Picture, atlas: [2]f32) -> string {
  canvas := Box {
    size = shared.picture_size(picture),
  }
  for sprite, index in picture.sprites {
    values := transmute([12]f32)sprite
    for value in values {
      if math.is_nan(value) || math.is_inf(value) {
        return fmt.tprintf("Sprite %d has a value that is not a number: %v", index, sprite)
      }
    }
    if !box_contains(canvas, {sprite.position, sprite.size}) {
      return fmt.tprintf("Sprite %d is outside the picture: %v", index, sprite)
    }
    end := sprite.source + sprite.extent
    low := [2]f32{min(sprite.source.x, end.x), min(sprite.source.y, end.y)}
    high := [2]f32{max(sprite.source.x, end.x), max(sprite.source.y, end.y)}
    if !box_contains({size = atlas}, {low, high - low}) {
      return fmt.tprintf("Sprite %d is outside the atlas: %v", index, sprite)
    }
  }
  texts, hidden := text_boxes(picture.sprites[:])
  if text, ok := hidden.?; ok {
    return fmt.tprintf("A box hides a part of the text at %v", text)
  }
  for first, index in texts {
    for second in texts[index + 1:] {
      if boxes_overlap(first, second) {
        return fmt.tprintf("Two texts overlap: %v and %v", first.box, second.box)
      }
    }
  }
  return ""
}

@(private)
atlas_size :: proc(t: ^testing.T) -> [2]f32 {
  atlas, error := png.load_from_bytes(ATLAS, {}, context.temp_allocator)
  testing.expect_value(t, error, nil)
  return {f32(atlas.width), f32(atlas.height)}
}

@(private)
longest_prompts :: proc() -> (prompts: [shared.Action]shared.Prompt) {
  for &prompt in prompts {
    for len(prompt.name) < shared.PROMPT_LIMIT {
      append(&prompt.name, 'W')
    }
  }
  return prompts
}

@(private = "file")
Check :: struct {
  t:       ^testing.T,
  fixture: ^Fixture,
  layout:  shared.Picture_Layout,
  atlas:   [2]f32,
  scene:   string,
  online:  shared.Online_Status,
}

@(private = "file")
check_frame :: proc(check: ^Check, pressed: shared.Actions = {}, fraction: f32 = 0) -> bool {
  input := shared.View_Input {
    seconds       = shared.TICK_SECONDS,
    tick_fraction = fraction,
    pressed       = pressed,
    prompts       = longest_prompts(),
    online        = check.online,
    touch         = check.layout.scale > shared.picture_layout(check.layout.pixels, .Window).scale,
  }
  fixture := check.fixture
  fixture_update(fixture, input, check.layout, staged = false)
  fault := layout_fault(&fixture.frame.picture, check.atlas)
  return testing.expectf(
    check.t,
    fault == "",
    "%s, %v, menu %v, item %d, canvas %v: %s",
    check.scene,
    fixture.settings.language,
    fixture.view.menu.page,
    fixture.view.menu.item,
    check.layout.canvas,
    fault,
  )
}

@(private = "file")
check_menu :: proc(check: ^Check) -> bool {
  menu := &check.fixture.view.menu
  for page in Page {
    if page == .Closed {
      continue
    }
    menu^ = {
      page = page,
    }
    for item := 0; item == 0 || menu.item != 0; item += 1 {
      check_frame(check) or_return
      if page == .Controls {
        menu.waiting = true
        check_frame(check) or_return
        menu.waiting = false
      }
      check_frame(check, {.Down}) or_return
    }
  }
  menu^ = {}
  return true
}

@(private)
each_layout :: proc() -> []shared.Picture_Layout {
  layouts := make([dynamic]shared.Picture_Layout, context.temp_allocator)
  for kind in shared.Picture_Kind {
    for output in OUTPUTS {
      layout := shared.picture_layout(output, kind)
      if !slice.contains(layouts[:], layout) {
        append(&layouts, layout)
      }
    }
  }
  append(&layouts, shared.picture_layout(shared.CANVAS_SMALLEST_TOUCH * 3, .Window, 3))
  for c in TOUCH_OUTPUTS {
    append(&layouts, shared.picture_layout(c.output, .Window, c.density))
  }
  return layouts[:]
}

@(test)
each_scene_and_menu_page_fits_the_picture :: proc(t: ^testing.T) {
  check := Check {
    t     = t,
    atlas = atlas_size(t),
  }
  for scene in SCENES {
    for language in shared.Language {
      for layout in each_layout() {
        fixture := fixture_create()
        defer free(fixture)
        scene.prepare(fixture)
        fixture.settings.language = language
        check.fixture = fixture
        check.layout = layout
        check.scene = scene.name
        if !check_frame(&check) || !check_menu(&check) {
          return
        }
      }
    }
  }
}

@(test)
the_page_to_play_together_fits_with_long_names :: proc(t: ^testing.T) {
  check := Check {
    t     = t,
    atlas = atlas_size(t),
    scene = "together",
  }
  for language in shared.Language {
    for layout in each_layout() {
      fixture := fixture_create()
      defer free(fixture)
      fixture.settings.language = language
      shared.text_set(&fixture.settings.name, "WWWWWWWWWWWWWWWW")
      shared.text_set(
        &fixture.settings.server,
        strings.repeat("w", shared.TEXT_SETTING_BYTES, context.temp_allocator),
      )
      fixture.rules.guest_slots = len(fixture.rules.guests)
      start := fixture.rules.actors[game.PLAYER].hex
      for &guest, index in fixture.rules.guests {
        guest.hex = {start.column + i16(index % 16) - 8, start.row + i16(index / 16) - 8}
        guest.activity = .Walk
        append(&fixture.rules.names[index], "WWWWWWWWWWWWWWWW")
      }
      check.fixture = fixture
      check.layout = layout
      check.online = {}
      if !check_frame(&check) {
        return
      }
      for character in 0 ..< len(game.Character) {
        fixture.settings.character = character
        for state in shared.Online_State {
          for refusal in shared.Online_Refusal {
            check.online = {state, refusal}
            fixture.view.menu = {
              page = .Together,
            }
            if !check_frame(&check) {
              return
            }
          }
        }
      }
    }
  }
}

@(test)
each_tick_of_a_bot_game_fits_the_picture_in_english :: proc(t: ^testing.T) {
  check_bot_game(t, .English)
}

@(test)
each_tick_of_a_bot_game_fits_the_picture_in_german :: proc(t: ^testing.T) {
  check_bot_game(t, .German)
}

@(test)
each_tick_of_a_bot_game_fits_the_picture_in_polish :: proc(t: ^testing.T) {
  check_bot_game(t, .Polish)
}

#assert(len(shared.Language) == 3)

check_bot_game :: proc(t: ^testing.T, language: shared.Language) {
  check := Check {
    t     = t,
    atlas = atlas_size(t),
    scene = "bot",
  }
  for layout in each_layout() {
    fixture := fixture_create()
    defer free(fixture)
    fixture.settings.language = language
    check.fixture = fixture
    check.layout = layout
    rules := &fixture.rules
    for !game.bot_finished(rules) && rules.tick < shared.BOT_LIMIT_TICKS {
      game.state_step(rules, game.bot_input(rules))
      if !check_frame(&check, fraction = f32(rules.tick % 4) / 4) {
        return
      }
    }
  }
}

@(test)
the_text_is_readable_at_each_display_scale :: proc(t: ^testing.T) {
  cases := [?]struct {
    output: [2]int,
    scale:  f32,
    text:   int,
  } {
    {{640, 360}, 1, 1},
    {{1280, 720}, 1.5, 2},
    {{1280, 720}, 1, 2},
    {{1280, 800}, 1, 2},
    {{2560, 1440}, 1, 4},
    {{2560, 1440}, 1.5, 4},
    {{3840, 2160}, 2, 6},
    {{7680, 3240}, 2, 9},
  }
  for c in cases {
    for kind in shared.Picture_Kind {
      scale := shared.canvas_scale(shared.picture_layout(c.output, kind), c.output)
      testing.expect_value(t, scale, c.text)
      points := f32(scale) * GLYPH_EXTENT.y / c.scale
      testing.expectf(t, points >= SMALLEST_TEXT_POINTS, "%v gives %v points", c, points)
    }
  }
}

@(test)
the_layout_check_finds_each_fault :: proc(t: ^testing.T) {
  atlas := atlas_size(t)
  smallest := shared.CANVAS_SMALLEST
  edge := [2]f32{f32(smallest.x), f32(smallest.y)}
  frame := new(shared.Frame)
  defer free(frame)
  start :: proc(frame: ^shared.Frame) {
    shared.frame_clear(frame, shared.picture_layout(shared.CANVAS_SMALLEST, .Fixed))
  }
  expect :: proc(t: ^testing.T, frame: ^shared.Frame, atlas: [2]f32, part: string) {
    fault := layout_fault(&frame.picture, atlas)
    testing.expectf(t, strings.contains(fault, part), "%q is not %q", fault, part)
  }
  start(frame)
  draw_text(frame, "First", {10, 10}, LIGHT)
  draw_text(frame, "Second", {40, 10}, LIGHT)
  draw_text(frame, "Third", {10, 18}, LIGHT)
  testing.expect_value(t, layout_fault(&frame.picture, atlas), "")
  draw_text(frame, "Fourth", {60, 17}, LIGHT)
  expect(t, frame, atlas, "Two texts overlap")

  start(frame)
  draw_text(frame, "Below", {10, 10}, LIGHT)
  draw_box(frame, {5, 5}, {50, 20}, DARK)
  draw_text(frame, "Above", {12, 12}, LIGHT)
  testing.expect_value(t, layout_fault(&frame.picture, atlas), "")
  start(frame)
  draw_text(frame, "Below", {10, 10}, LIGHT)
  draw_box(frame, {15, 5}, {50, 20}, DARK)
  expect(t, frame, atlas, "A box hides a part")
  start(frame)
  draw_text(frame, "Below", {10, 10}, LIGHT)
  draw_box(frame, {5, 5}, {50, 20}, {0, 0, 0, 0.5})
  draw_text(frame, "Above", {12, 12}, LIGHT)
  expect(t, frame, atlas, "Two texts overlap")

  for position in ([?][2]f32{{-1, 5}, {5, -1}, {edge.x - 9, 5}, {5, edge.y - 9}}) {
    start(frame)
    draw_box(frame, position, {10, 10}, LIGHT)
    expect(t, frame, atlas, "is outside the picture")
  }
  for value in ([?]f32{math.nan_f32(), math.inf_f32(1), math.inf_f32(-1)}) {
    for field in 0 ..< 12 {
      start(frame)
      draw_box(frame, {5, 5}, {10, 10}, LIGHT)
      values := (^[12]f32)(&frame.sprites[0])
      values[field] = value
      expect(t, frame, atlas, "has a value that is not a number")
    }
  }
  for source in ([?][2]f32{{-1, 0}, {0, -1}, {atlas.x - 15, 0}, {0, atlas.y - 15}}) {
    start(frame)
    shared.frame_sprite(frame, {{5, 5}, {16, 16}, source, {16, 16}, LIGHT})
    expect(t, frame, atlas, "is outside the atlas")
  }
}

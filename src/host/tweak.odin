package main

import "core:fmt"
import "core:log"
import "core:math"
import "core:strings"
import "vendor:microui"

import "../shared"
import "engine:platform"

@(private = "file")
OVERLAY_WIDTH :: 340
@(private = "file")
OVERLAY_HEIGHT :: 560
@(private = "file")
OVERLAY_LINES :: 720
@(private = "file")
TOUCH_SCROLLBAR :: 24
@(private = "file")
TOUCH_LINE_POINTS :: 1.3
@(private = "file")
TWEAK_TITLE :: "Look (F1)"
NO_CLIP :: microui.Rect{0, 0, 1 << 20, 1 << 20}

Tweak_Panel :: struct {
  open:    bool,
  started: bool,
  hovered: bool,
  scale:   int,
  output:  [2]int,
  front:   string,
  ui:      microui.Context,
  tweaks:  shared.Tweaks,
  timing:  Timing_Table,
  fps:     Fps_Counter,
  sprites: [dynamic; shared.MAX_SPRITES]shared.Sprite,
}

tweak_toggle :: proc(panel: ^Tweak_Panel, overlays: shared.Overlays) {
  if .Sliders in overlays {
    panel.open = !panel.open
    panel.front = TWEAK_TITLE
  }
  if .Times in overlays {
    panel.timing.open = !panel.timing.open
    panel.front = TIMING_TITLE
  }
  if .Fps in overlays {
    panel.fps = {
      open = !panel.fps.open,
    }
  }
}

tweak_overlays :: proc(panel: ^Tweak_Panel) -> (overlays: shared.Overlays) {
  if panel.open {
    overlays += {.Sliders}
  }
  if panel.timing.open {
    overlays += {.Times}
  }
  if panel.fps.open {
    overlays += {.Fps}
  }
  return
}

tweak_update :: proc(
  panel: ^Tweak_Panel,
  frame: ^shared.Frame,
  pointer: platform.Pointer,
  output: [2]int,
  touch_density: f32 = 0,
) {
  clear(&panel.sprites)
  panel.scale = tweak_scale(frame, output, touch_density)
  if panel.fps.open {
    fps_draw(panel, tweak_room(panel, frame, output))
  }
  if !panel.open && !panel.timing.open {
    panel.hovered = false
    return
  }
  if !panel.started {
    microui.init(&panel.ui)
    panel.ui.text_width = microui.default_atlas_text_width
    panel.ui.text_height = microui.default_atlas_text_height
    panel.started = true
    if touch_density > 0 {
      panel.ui.style.scrollbar_size = TOUCH_SCROLLBAR
    }
  }
  if pointer.pressed {
    resting := platform.Pointer {
      position = pointer.position,
    }
    tweak_pass(panel, frame, resting, output)
    tweak_pass(panel, frame, resting, output)
  }
  if pointer.pressed && pointer.released {
    pressing := pointer
    pressing.released = false
    tweak_pass(panel, frame, pressing, output)
    releasing := pointer
    releasing.pressed = false
    releasing.wheel = 0
    tweak_pass(panel, frame, releasing, output)
  } else {
    tweak_pass(panel, frame, pointer, output)
  }
  panel.hovered = panel.ui.hover_root != nil || panel.ui.focus_id != 0
  tweak_sprites(panel)
}

@(private = "file")
tweak_scale :: proc(frame: ^shared.Frame, output: [2]int, touch_density: f32) -> int {
  scale := max((output.y + OVERLAY_LINES / 2) / OVERLAY_LINES, 1)
  wanted := int(math.ceil(TOUCH_LINE_POINTS * touch_density))
  most := world_right(frame, output) / (OVERLAY_WIDTH + 10)
  return max(scale, min(wanted, most))
}

@(private = "file")
world_right :: proc(frame: ^shared.Frame, output: [2]int) -> int {
  world := frame.layout.world.x
  return world if world > 0 else output.x
}

@(private = "file")
tweak_room :: proc(panel: ^Tweak_Panel, frame: ^shared.Frame, output: [2]int) -> [2]i32 {
  size := [2]int{world_right(frame, output), output.y} / panel.scale
  return {i32(size.x), i32(size.y)}
}

tweak_aim :: proc(panel: ^Tweak_Panel, pointer: platform.Pointer) {
  if !pointer.pressed || !panel.started || !(panel.open || panel.timing.open) {
    return
  }
  place := pointer_place(panel, pointer)
  panel.hovered = false
  roots := &panel.ui.root_list
  for window in roots.items[:roots.idx] {
    low := [2]i32{window.rect.x, window.rect.y}
    high := low + {window.rect.w, window.rect.h}
    panel.hovered |= place.x >= low.x && place.y >= low.y && place.x < high.x && place.y < high.y
  }
}

@(private = "file")
pointer_place :: proc(panel: ^Tweak_Panel, pointer: platform.Pointer) -> [2]i32 {
  return [2]i32{i32(pointer.position.x), i32(pointer.position.y)} / i32(panel.scale)
}

@(private = "file")
tweak_pass :: proc(
  panel: ^Tweak_Panel,
  frame: ^shared.Frame,
  pointer: platform.Pointer,
  output: [2]int,
) {
  tweak_input(panel, pointer)
  microui.begin(&panel.ui)
  if panel.output != output {
    panel.output = output
    for title in ([?]string{TWEAK_TITLE, TIMING_TITLE}) {
      microui.get_container(&panel.ui, title).rect = {}
    }
  }
  if panel.front != "" {
    microui.bring_to_front(&panel.ui, microui.get_container(&panel.ui, panel.front))
    panel.front = ""
  }
  room := tweak_room(panel, frame, output)
  if panel.open {
    tweak_window(panel, frame, room)
  }
  if panel.timing.open {
    timing_window(&panel.timing, &panel.ui, room)
  }
  microui.end(&panel.ui)
}

@(private = "file")
tweak_input :: proc(panel: ^Tweak_Panel, pointer: platform.Pointer) {
  ui := &panel.ui
  place := pointer_place(panel, pointer)
  microui.input_mouse_move(ui, place.x, place.y)
  if pointer.pressed {
    microui.input_mouse_down(ui, place.x, place.y, .LEFT)
  }
  if pointer.released {
    microui.input_mouse_up(ui, place.x, place.y, .LEFT)
  }
  if pointer.wheel != 0 {
    microui.input_scroll(ui, 0, i32(-pointer.wheel * 30))
  }
}

@(private = "file")
tweak_window :: proc(panel: ^Tweak_Panel, frame: ^shared.Frame, room: [2]i32) {
  ui := &panel.ui
  height := min(OVERLAY_HEIGHT, room.y - 20)
  place := microui.Rect{max(room.x - OVERLAY_WIDTH - 10, 0), 10, OVERLAY_WIDTH, height}
  window := microui.get_container(ui, TWEAK_TITLE)
  window.open = true
  if !microui.begin_window(ui, TWEAK_TITLE, place) {
    return
  }
  defer microui.end_window(ui)
  panel.open = bool(window.open)
  microui.layout_row(ui, {100, 100, -1})
  if .SUBMIT in microui.button(ui, "Reset") {
    clear(&panel.tweaks.entries)
  }
  if .SUBMIT in microui.button(ui, "Log values") {
    log_tweaks(panel, frame)
  }
  microui.label(ui, "")
  group := ""
  shown := false
  for knob in frame.knobs {
    if knob.group != group {
      group = knob.group
      shown = .ACTIVE in microui.header(ui, group, {.EXPANDED})
    }
    if !shown {
      continue
    }
    microui.layout_row(ui, {120, -1})
    microui.label(ui, knob.name)
    microui.push_id(ui, uintptr(knob.key))
    value := knob.value
    if .CHANGE in microui.slider(ui, &value, knob.low, knob.high) {
      if !shared.tweaks_set(&panel.tweaks, knob.key, value) {
        log.warn("There are too many tweaked values")
      }
    }
    microui.pop_id(ui)
  }
}

@(private = "file")
log_tweaks :: proc(panel: ^Tweak_Panel, frame: ^shared.Frame) {
  text := strings.builder_make(context.temp_allocator)
  for knob in frame.knobs {
    if _, ok := shared.tweaks_find(&panel.tweaks, knob.key); ok {
      fmt.sbprintf(
        &text,
        "\n  %s, %s: %.3f, was %.3f",
        knob.group,
        knob.name,
        knob.value,
        knob.initial,
      )
    }
  }
  log.infof("Tweaked values:%s", strings.to_string(text))
}

@(private = "file")
tweak_sprites :: proc(panel: ^Tweak_Panel) {
  clip := NO_CLIP
  command: ^microui.Command
  for variant in microui.next_command_iterator(&panel.ui, &command) {
    switch part in variant {
    case ^microui.Command_Jump:
    case ^microui.Command_Clip:
      clip = part.rect
    case ^microui.Command_Rect:
      add_box(panel, part.rect, part.color, clip)
    case ^microui.Command_Text:
      add_text(panel, part.str, part.pos, part.color, clip)
    case ^microui.Command_Icon:
      icon := microui.default_atlas[int(part.id)]
      place := microui.Rect {
        part.rect.x + (part.rect.w - icon.w) / 2,
        part.rect.y + (part.rect.h - icon.h) / 2,
        icon.w,
        icon.h,
      }
      add_sprite(panel, place, icon, part.color, clip, false)
    }
  }
}

add_box :: proc(
  panel: ^Tweak_Panel,
  place: microui.Rect,
  color: microui.Color,
  clip: microui.Rect,
) {
  white := microui.default_atlas[microui.DEFAULT_ATLAS_WHITE]
  add_sprite(panel, place, {white.x + 1, white.y + 1, 1, 1}, color, clip, true)
}

add_text :: proc(
  panel: ^Tweak_Panel,
  text: string,
  place: microui.Vec2,
  color: microui.Color,
  clip: microui.Rect,
) {
  left := place.x
  for letter in text {
    glyph := microui.default_atlas[microui.DEFAULT_ATLAS_FONT + min(int(letter), 127)]
    add_sprite(panel, {left, place.y, glyph.w, glyph.h}, glyph, color, clip, false)
    left += glyph.w
  }
}

@(private = "file")
add_sprite :: proc(
  panel: ^Tweak_Panel,
  place, source: microui.Rect,
  color: microui.Color,
  clip: microui.Rect,
  solid: bool,
) {
  left := max(place.x, clip.x)
  top := max(place.y, clip.y)
  right := min(place.x + place.w, clip.x + clip.w)
  bottom := min(place.y + place.h, clip.y + clip.h)
  if left >= right || top >= bottom {
    return
  }
  corner := [2]f32{f32(source.x), f32(source.y)}
  extent := [2]f32{f32(source.w), f32(source.h)}
  if !solid {
    corner += {f32(left - place.x), f32(top - place.y)}
    extent = {f32(right - left), f32(bottom - top)}
  }
  scale := f32(panel.scale)
  append(
    &panel.sprites,
    shared.Sprite {
      position = [2]f32{f32(left), f32(top)} * scale,
      size = [2]f32{f32(right - left), f32(bottom - top)} * scale,
      source = corner,
      extent = extent,
      color = [4]f32{f32(color.r), f32(color.g), f32(color.b), f32(color.a)} / 255,
    },
  )
}

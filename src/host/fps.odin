package main

import "core:fmt"
import "vendor:microui"

@(private = "file")
FPS_SECONDS :: 0.5
@(private = "file")
FPS_PADDING :: 4
@(private = "file")
FPS_TOP :: 10

Fps_Counter :: struct {
  open:    bool,
  frames:  int,
  seconds: f64,
  shown:   int,
}

fps_add :: proc(counter: ^Fps_Counter, seconds: f64) {
  if !counter.open || seconds <= 0 {
    return
  }
  counter.frames += 1
  counter.seconds += seconds
  if counter.seconds >= FPS_SECONDS || counter.shown == 0 {
    counter.shown = int(f64(counter.frames) / counter.seconds + 0.5)
  }
  if counter.seconds >= FPS_SECONDS {
    counter.frames = 0
    counter.seconds = 0
  }
}

fps_draw :: proc(panel: ^Tweak_Panel, room: [2]i32) {
  text := fmt.tprintf("%d FPS", panel.fps.shown)
  width := microui.default_atlas_text_width(nil, text)
  height := microui.default_atlas_text_height(nil)
  box := microui.Rect{(room.x - width) / 2, FPS_TOP, width, height}
  back := microui.expand_rect(box, FPS_PADDING)
  add_box(panel, back, {0, 0, 0, 170}, NO_CLIP)
  add_text(panel, text, {box.x, box.y}, {255, 255, 255, 255}, NO_CLIP)
}

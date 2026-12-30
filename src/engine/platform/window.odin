package platform

import "base:runtime"
import sdl "vendor:sdl3"

import "../../shared"

Callbacks :: struct {
  user_data: rawptr,
  start:     proc(user_data: rawptr, window: ^Window) -> bool,
  frame:     proc(user_data: rawptr, window: ^Window),
  stop:      proc(user_data: rawptr),
}

Away :: enum {
  Unfocused,
  Minimized,
}

Window :: struct {
  handle:          ^sdl.Window,
  gamepad:         ^sdl.Gamepad,
  input:           Window_Input,
  devices:         Device_State,
  codes:           [shared.Device]Codes,
  capture:         Maybe(shared.Action),
  typing:          bool,
  shift:           bool,
  enter_says:      bool,
  pointer_hidden:  bool,
  away:            bit_set[Away],
  callbacks:       Callbacks,
  saved_context:   runtime.Context,
  quit_requested:  bool,
  failed:          bool,
  minimum:         [2]int,
  display:         sdl.DisplayID,
  content_scale:   f32,
  gamepad_seen:    bool,
  gamepad_buttons: bit_set[0 ..< 32],
}

window_quit :: proc(window: ^Window, failed := false) {
  window.quit_requested = true
  window.failed |= failed
}

#+build js
package platform

import "core:sys/wasm/js"
import sdl "vendor:sdl3"

import "../../shared"
import "engine:page"

@(private = "file")
WHEEL_STEP :: 100.0

@(private = "file")
Key :: struct {
  code: string,
  scan: sdl.Scancode,
  name: string,
}

@(private = "file", rodata)
KEYS := [?]Key {
  {"KeyA", .A, "A"},
  {"KeyB", .B, "B"},
  {"KeyC", .C, "C"},
  {"KeyD", .D, "D"},
  {"KeyE", .E, "E"},
  {"KeyF", .F, "F"},
  {"KeyG", .G, "G"},
  {"KeyH", .H, "H"},
  {"KeyI", .I, "I"},
  {"KeyJ", .J, "J"},
  {"KeyK", .K, "K"},
  {"KeyL", .L, "L"},
  {"KeyM", .M, "M"},
  {"KeyN", .N, "N"},
  {"KeyO", .O, "O"},
  {"KeyP", .P, "P"},
  {"KeyQ", .Q, "Q"},
  {"KeyR", .R, "R"},
  {"KeyS", .S, "S"},
  {"KeyT", .T, "T"},
  {"KeyU", .U, "U"},
  {"KeyV", .V, "V"},
  {"KeyW", .W, "W"},
  {"KeyX", .X, "X"},
  {"KeyY", .Y, "Y"},
  {"KeyZ", .Z, "Z"},
  {"Digit1", ._1, "1"},
  {"Digit2", ._2, "2"},
  {"Digit3", ._3, "3"},
  {"Digit4", ._4, "4"},
  {"Digit5", ._5, "5"},
  {"Digit6", ._6, "6"},
  {"Digit7", ._7, "7"},
  {"Digit8", ._8, "8"},
  {"Digit9", ._9, "9"},
  {"Digit0", ._0, "0"},
  {"Space", .SPACE, "Space"},
  {"Escape", .ESCAPE, "Escape"},
  {"Enter", .RETURN, "Return"},
  {"Tab", .TAB, "Tab"},
  {"Backspace", .BACKSPACE, "Backspace"},
  {"ArrowUp", .UP, "Up"},
  {"ArrowDown", .DOWN, "Down"},
  {"ArrowLeft", .LEFT, "Left"},
  {"ArrowRight", .RIGHT, "Right"},
  {"ShiftLeft", .LSHIFT, "Left Shift"},
  {"ShiftRight", .RSHIFT, "Right Shift"},
  {"ControlLeft", .LCTRL, "Left Ctrl"},
  {"ControlRight", .RCTRL, "Right Ctrl"},
  {"AltLeft", .LALT, "Left Alt"},
  {"AltRight", .RALT, "Right Alt"},
  {"Minus", .MINUS, "-"},
  {"Equal", .EQUALS, "="},
  {"BracketLeft", .LEFTBRACKET, "["},
  {"BracketRight", .RIGHTBRACKET, "]"},
  {"Semicolon", .SEMICOLON, ";"},
  {"Quote", .APOSTROPHE, "'"},
  {"Comma", .COMMA, ","},
  {"Period", .PERIOD, "."},
  {"Slash", .SLASH, "/"},
  {"Backslash", .BACKSLASH, "\\"},
  {"Backquote", .GRAVE, "`"},
  {"F1", .F1, "F1"},
  {"F2", .F2, "F2"},
  {"F3", .F3, "F3"},
}

@(private = "file", rodata)
BUTTONS := [?]sdl.GamepadButton {
  .SOUTH,
  .EAST,
  .WEST,
  .NORTH,
  .LEFT_SHOULDER,
  .RIGHT_SHOULDER,
  .INVALID,
  .INVALID,
  .BACK,
  .START,
  .LEFT_STICK,
  .RIGHT_STICK,
  .DPAD_UP,
  .DPAD_DOWN,
  .DPAD_LEFT,
  .DPAD_RIGHT,
  .GUIDE,
}

@(private = "file", rodata)
BUTTON_NAMES := #partial [sdl.GamepadButton]string {
  .SOUTH          = "A",
  .EAST           = "B",
  .WEST           = "X",
  .NORTH          = "Y",
  .BACK           = "View",
  .START          = "Menu",
  .GUIDE          = "Guide",
  .LEFT_STICK     = "LS",
  .RIGHT_STICK    = "RS",
  .LEFT_SHOULDER  = "LB",
  .RIGHT_SHOULDER = "RB",
  .DPAD_UP        = "Up",
  .DPAD_DOWN      = "Down",
  .DPAD_LEFT      = "Left",
  .DPAD_RIGHT     = "Right",
}

window_open :: proc(window: ^Window, canvas: string) {
  js.add_window_event_listener(.Key_Down, window, on_key)
  js.add_window_event_listener(.Key_Up, window, on_key)
  js.add_event_listener(canvas, .Pointer_Down, window, on_pointer)
  js.add_window_event_listener(.Pointer_Up, window, on_pointer)
  js.add_window_event_listener(.Pointer_Cancel, window, on_pointer)
  js.add_window_event_listener(.Pointer_Move, window, on_pointer)
  js.add_event_listener(canvas, .Pointer_Leave, window, on_leave)
  js.add_event_listener(canvas, .Wheel, window, on_wheel)
  js.add_window_event_listener(.Blur, window, on_focus)
  js.add_window_event_listener(.Focus, window, on_focus)
  js.add_document_event_listener(.Visibility_Change, window, on_visibility)
}

window_size :: proc(window: ^Window) -> [2]int {
  size: [2]i32
  page.page_canvas_size(&size)
  return {int(size.x), int(size.y)}
}

window_set_full_screen :: proc(window: ^Window, full_screen: bool) {
  page.page_full_screen(full_screen)
}

window_full_screen_changed :: proc(window: ^Window, on: bool) {
  event: sdl.Event
  event.type = .WINDOW_ENTER_FULLSCREEN if on else .WINDOW_LEAVE_FULLSCREEN
  input_handle_event(window, event)
}

window_hide_pointer :: proc(window: ^Window, hidden: bool) {
  if window.pointer_hidden != hidden {
    page.page_hide_pointer(hidden)
    window.pointer_hidden = hidden
  }
}

window_touch_density :: proc() -> f32 {
  return f32(js.device_pixel_ratio()) if page.page_touch() else 0
}

window_poll_gamepad :: proc(window: ^Window) {
  if .Unfocused in window.away {
    return
  }
  state: js.Gamepad_State
  found := false
  for index in 0 ..< 4 {
    if js.get_gamepad_state(index, &state) && state.connected {
      found = true
      break
    }
  }
  if !found {
    if window.gamepad_buttons != {} || window.gamepad_seen {
      window.gamepad_buttons = {}
      window.gamepad_seen = false
      window.input.interrupted |= window.input.device == .Gamepad
      window.devices = {}
    }
    return
  }
  window.gamepad_seen = true
  down: type_of(window.gamepad_buttons)
  for index in 0 ..< min(state.button_count, len(BUTTONS)) {
    if state.buttons[index].pressed {
      down += {index}
    }
  }
  for button, index in BUTTONS {
    if button != .INVALID && (index in down) != (index in window.gamepad_buttons) {
      event: sdl.Event
      event.type = .GAMEPAD_BUTTON_DOWN if index in down else .GAMEPAD_BUTTON_UP
      event.gbutton.button = u8(button)
      event.gbutton.down = index in down
      input_handle_event(window, event)
    }
  }
  window.gamepad_buttons = down
  if state.axis_count >= 2 {
    input_move_stick(window, {f32(state.axes[0]), f32(state.axes[1])})
  }
}

window_prompts :: proc(window: ^Window) -> (prompts: [shared.Action]shared.Prompt) {
  for &prompt, action in prompts {
    name := ""
    if window.input.device == .Gamepad {
      name = BUTTON_NAMES[sdl.GamepadButton(window.codes[.Gamepad][action] - BUTTON_OFFSET)]
    } else {
      code := sdl.Scancode(window.codes[.Keyboard][action])
      for key in KEYS {
        if key.scan == code {
          name = key.name
          break
        }
      }
    }
    append(&prompt.name, name)
    append(&prompt.position_name, name)
  }
  return prompts
}

@(private)
gamepad_added :: proc(window: ^Window, id: sdl.JoystickID) {
}

@(private)
gamepad_removed :: proc(window: ^Window, id: sdl.JoystickID) {
}

@(private)
pointer_density :: proc(window: ^Window) -> f32 {
  return f32(js.device_pixel_ratio())
}

@(private = "file")
on_key :: proc(e: js.Event) {
  window := (^Window)(e.user_data)
  if e.data.key.meta || e.data.key.ctrl {
    return
  }
  for key in KEYS {
    if key.code == e.data.key.code {
      event: sdl.Event
      event.type = .KEY_DOWN if e.kind == .Key_Down else .KEY_UP
      event.key.scancode = key.scan
      event.key.down = e.kind == .Key_Down
      event.key.repeat = e.data.key.repeat
      input_handle_event(window, event)
      js.event_prevent_default()
      return
    }
  }
}

@(private = "file")
on_pointer :: proc(e: js.Event) {
  window := (^Window)(e.user_data)
  mouse := e.data.mouse
  if !mouse.pointer.is_primary {
    return
  }
  place := [2]f32{f32(i32(mouse.client.x)), f32(i32(mouse.client.y))}
  event: sdl.Event
  if e.kind == .Pointer_Move {
    before := window.input.pointer.position / pointer_density(window)
    event.type = .MOUSE_MOTION
    event.motion.x = place.x
    event.motion.y = place.y
    event.motion.xrel = place.x - before.x
    event.motion.yrel = place.y - before.y
  } else {
    event.type = .MOUSE_BUTTON_DOWN if e.kind == .Pointer_Down else .MOUSE_BUTTON_UP
    event.button.button = u8(mouse.button) + sdl.BUTTON_LEFT
    if e.kind == .Pointer_Cancel {
      event.button.button = sdl.BUTTON_LEFT
    }
    event.button.down = e.kind == .Pointer_Down
    event.button.x = place.x
    event.button.y = place.y
  }
  window.shift = mouse.shift
  input_handle_event(window, event)
}

@(private)
shift_is_held :: proc(window: ^Window) -> bool {
  return window.shift
}

@(private = "file")
on_leave :: proc(e: js.Event) {
  event: sdl.Event
  event.type = .WINDOW_MOUSE_LEAVE
  input_handle_event((^Window)(e.user_data), event)
}

@(private = "file")
on_wheel :: proc(e: js.Event) {
  event: sdl.Event
  event.type = .MOUSE_WHEEL
  event.wheel.y = f32(-e.data.wheel.delta.y / WHEEL_STEP)
  input_handle_event((^Window)(e.user_data), event)
  js.event_prevent_default()
}

@(private = "file")
on_focus :: proc(e: js.Event) {
  event: sdl.Event
  event.type = .WINDOW_FOCUS_LOST if e.kind == .Blur else .WINDOW_FOCUS_GAINED
  input_handle_event((^Window)(e.user_data), event)
}

@(private = "file")
on_visibility :: proc(e: js.Event) {
  event: sdl.Event
  event.type = .WINDOW_RESTORED if e.data.visibility_change.is_visible else .WINDOW_MINIMIZED
  input_handle_event((^Window)(e.user_data), event)
}

@(private)
window_paste :: proc(window: ^Window) {
}

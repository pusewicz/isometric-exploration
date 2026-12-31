package platform

import "core:math/linalg"
import sdl "vendor:sdl3"

import "../../shared"

Window_Input :: struct {
  using input:   shared.Input,
  device:        shared.Device,
  captured:      Maybe(Captured),
  full_screen:   Maybe(bool),
  touch:         bool,
  touch_density: f32,
  screen_fixed:  bool,
  interrupted:   bool,
  overlays:      shared.Overlays,
  pointer:       Pointer,
  typed:         shared.Typed,
  erased:        int,
  pasted:        bool,
}

Pointer :: struct {
  position: [2]f32,
  inside:   bool,
  motion:   [2]f32,
  wheel:    f32,
  down:     bool,
  pressed:  bool,
  released: bool,
  turning:  bool,
  shift:    bool,
}

@(private)
Device_State :: struct {
  held:       [shared.Device]shared.Actions,
  stick:      [2]f32,
  stick_held: shared.Actions,
}

@(private = "file")
TWEAK_KEY :: sdl.Scancode.F1
TIMING_KEY :: sdl.Scancode.F2
@(private = "file")
STICK_DEAD_ZONE :: 0.2
@(private = "file")
STICK_PRESS :: 0.5

window_take_input :: proc(window: ^Window) -> Window_Input {
  devices := &window.devices
  input := window.input
  input.held = devices.held[.Keyboard] | devices.held[.Gamepad]
  input.move = move_direction(input.held, devices.stick)
  window.input = {
    device = input.device,
    pointer = {
      position = input.pointer.position,
      inside = input.pointer.inside,
      down = input.pointer.down,
      turning = input.pointer.turning,
      shift = input.pointer.shift,
    },
  }
  return input
}

window_set_bindings :: proc(window: ^Window, settings: ^shared.Settings) {
  for &codes, device in window.codes {
    codes = bindings_codes(settings, device)
  }
  window.devices = {}
}

move_direction :: proc(held: shared.Actions, stick: [2]f32) -> [2]f32 {
  move := stick
  move.x += f32(int(.Right in held)) - f32(int(.Left in held))
  move.y += f32(int(.Down in held)) - f32(int(.Up in held))
  length := linalg.length(move)
  return move / length if length > 1 else move
}

@(private)
input_handle_event :: proc(window: ^Window, event: sdl.Event) {
  #partial switch event.type {
  case .KEY_DOWN, .KEY_UP:
    handle_key(window, event.key)
  case .TEXT_INPUT:
    if window.typing {
      append(&window.input.typed, string(event.text.text))
    }
  case .MOUSE_MOTION:
    density := pointer_density(window)
    window.input.pointer.position = [2]f32{event.motion.x, event.motion.y} * density
    window.input.pointer.motion += [2]f32{event.motion.xrel, event.motion.yrel}
    window.input.pointer.inside = .Unfocused not_in window.away
  case .WINDOW_MOUSE_LEAVE:
    window.input.pointer.inside = false
  case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
    if event.button.button == sdl.BUTTON_LEFT {
      pointer := &window.input.pointer
      pointer.position = [2]f32{event.button.x, event.button.y} * pointer_density(window)
      pointer.down = event.button.down
      pointer.shift = shift_is_held(window) || (pointer.shift && !event.button.down)
      pointer.pressed |= event.button.down
      pointer.released |= !event.button.down
    } else if event.button.button == sdl.BUTTON_MIDDLE {
      window.input.pointer.turning = event.button.down
    }
  case .MOUSE_WHEEL:
    window.input.pointer.wheel += event.wheel.y
  case .GAMEPAD_BUTTON_DOWN, .GAMEPAD_BUTTON_UP:
    code := int(event.gbutton.button) + BUTTON_OFFSET
    action, bound := find_action(&window.codes[.Gamepad], code)
    handle_code(window, .Gamepad, code, action, bound, event.gbutton.down)
  case .WINDOW_FOCUS_LOST:
    window.devices = {}
    window.away += {.Unfocused}
    window.input.interrupted = true
    window.input.pointer.released |= window.input.pointer.down
    window.input.pointer.down = false
    window.input.pointer.turning = false
    window.input.pointer.inside = false
  case .WINDOW_FOCUS_GAINED:
    window.away -= {.Unfocused}
  case .WINDOW_MINIMIZED:
    window.away += {.Minimized}
    window.input.interrupted = true
  case .WINDOW_RESTORED, .WINDOW_MAXIMIZED:
    window.away -= {.Minimized}
  case .WINDOW_ENTER_FULLSCREEN:
    window.input.full_screen = true
  case .WINDOW_LEAVE_FULLSCREEN:
    window.input.full_screen = false
  case .GAMEPAD_ADDED:
    gamepad_added(window, event.gdevice.which)
  case .GAMEPAD_REMOVED:
    gamepad_removed(window, event.gdevice.which)
  }
}

@(private)
input_move_stick :: proc(window: ^Window, raw: [2]f32) {
  devices := &window.devices
  devices.stick = stick_position(raw)
  if devices.stick != {} {
    window.input.device = .Gamepad
  }
  held: shared.Actions
  if devices.stick.x < -STICK_PRESS {
    held += {.Left}
  }
  if devices.stick.x > STICK_PRESS {
    held += {.Right}
  }
  if devices.stick.y < -STICK_PRESS {
    held += {.Up}
  }
  if devices.stick.y > STICK_PRESS {
    held += {.Down}
  }
  window.input.pressed += held - devices.stick_held
  devices.stick_held = held
}

@(private)
stick_position :: proc(raw: [2]f32) -> [2]f32 {
  length := linalg.length(raw)
  if length < STICK_DEAD_ZONE {
    return {}
  }
  return raw / length * min((length - STICK_DEAD_ZONE) / (1 - STICK_DEAD_ZONE), 1)
}

@(private = "file")
handle_key :: proc(window: ^Window, event: sdl.KeyboardEvent) {
  if window.typing {
    handle_typing_key(window, event)
    return
  }
  if event.repeat || (event.down && event.mod & sdl.KMOD_GUI != {}) {
    return
  }
  if event.scancode == TWEAK_KEY && window.capture == nil {
    window.input.overlays |= {.Sliders} if event.down else {}
    return
  }
  if event.scancode == TIMING_KEY && window.capture == nil {
    window.input.overlays |= {.Times} if event.down else {}
    return
  }
  action, bound := find_key_action(&window.codes[.Keyboard], event.scancode, window.enter_says)
  handle_code(window, .Keyboard, int(event.scancode), action, bound, event.down)
}

@(private = "file")
handle_typing_key :: proc(window: ^Window, event: sdl.KeyboardEvent) {
  if !event.down {
    return
  }
  window.input.device = .Keyboard
  #partial switch event.scancode {
  case .BACKSPACE:
    window.input.erased += 1
  case .RETURN, .KP_ENTER:
    window.input.pressed += {.Primary}
  case .ESCAPE:
    window.input.pressed += {.Menu}
  case .UP:
    window.input.pressed += {.Up}
  case .DOWN, .TAB:
    window.input.pressed += {.Down}
  case .V:
    if event.mod & (sdl.KMOD_GUI | sdl.KMOD_CTRL) != {} {
      window_paste(window)
    }
  }
}

@(private = "file")
handle_code :: proc(
  window: ^Window,
  device: shared.Device,
  code: int,
  action: shared.Action,
  bound, down: bool,
) {
  if down {
    window.input.device = device
    if wanted, capturing := window.capture.?; capturing {
      window.input.captured = Captured{device, wanted, code}
      window.capture = nil
      return
    }
  }
  if !bound {
    return
  }
  held := &window.devices.held[device]
  if down {
    held^ += {action}
    window.input.pressed += {action}
  } else {
    held^ -= {action}
  }
}

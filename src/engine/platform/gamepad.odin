#+build !js
package platform

import sdl "vendor:sdl3"

@(private = "file")
AXIS_RANGE :: 32767

@(private)
input_poll_gamepad :: proc(window: ^Window) {
  if window.gamepad == nil || .Unfocused in window.away {
    return
  }
  x := f32(sdl.GetGamepadAxis(window.gamepad, .LEFTX)) / AXIS_RANGE
  y := f32(sdl.GetGamepadAxis(window.gamepad, .LEFTY)) / AXIS_RANGE
  input_move_stick(window, {x, y})
}

@(private)
gamepad_added :: proc(window: ^Window, id: sdl.JoystickID) {
  if window.gamepad == nil {
    window.gamepad = sdl.OpenGamepad(id)
  }
}

@(private)
gamepad_removed :: proc(window: ^Window, id: sdl.JoystickID) {
  if window.gamepad != nil && sdl.GetGamepadID(window.gamepad) == id {
    sdl.CloseGamepad(window.gamepad)
    window.gamepad = nil
    window.input.interrupted |= window.input.device == .Gamepad
    window.devices = {}
    open_first_gamepad(window)
  }
}

@(private = "file")
open_first_gamepad :: proc(window: ^Window) {
  count: i32
  gamepads := sdl.GetGamepads(&count)
  defer sdl.free(gamepads)
  if count > 0 {
    window.gamepad = sdl.OpenGamepad(gamepads[0])
  }
}

@(private)
pointer_density :: proc(window: ^Window) -> f32 {
  if window.handle == nil {
    return 1
  }
  density := sdl.GetWindowPixelDensity(window.handle)
  return density if density > 0 else 1
}

@(private)
shift_is_held :: proc(window: ^Window) -> bool {
  return sdl.GetModState() & sdl.KMOD_SHIFT != {}
}

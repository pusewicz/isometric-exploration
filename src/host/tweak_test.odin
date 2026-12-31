#+build !js
package main

import "core:testing"

import "../shared"
import "engine:platform"

@(test)
a_dragged_slider_changes_one_value :: proc(t: ^testing.T) {
  panel := new(Tweak_Panel)
  defer free(panel)
  frame := new(shared.Frame)
  defer free(frame)
  append(&frame.knobs, shared.Knob{11, "Scene", "Sun", 0.5, 0.5, 0, 1})
  append(&frame.knobs, shared.Knob{12, "Scene", "Wind", 0.5, 0.5, 0, 1})
  output := [2]int{1280, 720}
  panel.open = true
  place := [2]f32{1240, 97}
  tweak_update(panel, frame, {position = place}, output)
  tweak_update(panel, frame, {position = place}, output)
  testing.expect(t, panel.hovered)
  _, early := shared.tweaks_find(&panel.tweaks, 11)
  testing.expect(t, !early)
  tweak_update(panel, frame, {position = place, pressed = true}, output)
  tweak_update(panel, frame, {position = place, released = true}, output)
  value, found := shared.tweaks_find(&panel.tweaks, 11)
  testing.expect(t, found)
  testing.expect(t, value > 0.7 && value <= 1)
  _, other := shared.tweaks_find(&panel.tweaks, 12)
  testing.expect(t, !other)
}

@(test)
a_tap_without_a_motion_before_it_changes_a_slider :: proc(t: ^testing.T) {
  for quick in ([?]bool{false, true}) {
    panel := new(Tweak_Panel)
    defer free(panel)
    frame := new(shared.Frame)
    defer free(frame)
    append(&frame.knobs, shared.Knob{11, "Scene", "Sun", 0.5, 0.5, 0, 1})
    output := [2]int{1280, 720}
    panel.open = true
    tweak_update(panel, frame, {}, output, true)
    testing.expect(t, !panel.hovered)
    tap := platform.Pointer {
      position = {1230, 97},
      pressed  = true,
      down     = !quick,
      released = quick,
    }
    tweak_aim(panel, tap)
    testing.expect(t, panel.hovered)
    tweak_update(panel, frame, tap, output, true)
    value, found := shared.tweaks_find(&panel.tweaks, 11)
    testing.expect(t, found)
    testing.expect(t, value > 0.7 && value <= 1)
    tweak_aim(panel, {position = {100, 97}, pressed = true})
    testing.expect(t, !panel.hovered)
  }
}

@(test)
the_sliders_leave_the_console_free_and_close_with_a_tap :: proc(t: ^testing.T) {
  panel := new(Tweak_Panel)
  defer free(panel)
  frame := new(shared.Frame)
  defer free(frame)
  output := [2]int{1280, 720}
  frame.layout = shared.layout_with_console(shared.picture_layout(output))
  world := f32(frame.layout.world.x)
  panel.open = true
  tweak_update(panel, frame, {}, output)
  tweak_aim(panel, {position = {world + 5, 97}, pressed = true})
  testing.expect(t, !panel.hovered)
  close := [2]f32{world - 20, 20}
  tweak_update(panel, frame, {position = close, pressed = true, down = true}, output)
  testing.expect(t, panel.open)
  tweak_update(panel, frame, {position = close, released = true}, output)
  testing.expect(t, !panel.open)
  panel.open = true
  tweak_update(panel, frame, {}, output)
  testing.expect(t, panel.open)
  testing.expect(t, len(panel.sprites) > 0)
}

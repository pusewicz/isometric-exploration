#+build !js
package main

import "core:testing"

import "../shared"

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

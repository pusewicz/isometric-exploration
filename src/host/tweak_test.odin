#+build !js
package main

import "core:testing"
import "vendor:microui"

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
    tweak_update(panel, frame, {}, output, 0.5)
    testing.expect(t, !panel.hovered)
    tap := platform.Pointer {
      position = {1230, 97},
      pressed  = true,
      down     = !quick,
      released = quick,
    }
    tweak_aim(panel, tap)
    testing.expect(t, panel.hovered)
    tweak_update(panel, frame, tap, output, 0.5)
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

@(test)
the_sliders_are_large_enough_for_a_finger_and_fit_next_to_the_console :: proc(t: ^testing.T) {
  Case :: struct {
    points:  [2]int,
    density: int,
    scale:   int,
  }
  cases := [?]Case {
    {{844, 390}, 3, 4},
    {{750, 340}, 3, 4},
    {{667, 375}, 2, 2},
    {{1194, 834}, 2, 3},
    {{1366, 1024}, 2, 3},
  }
  for test in cases {
    panel := new(Tweak_Panel)
    defer free(panel)
    frame := new(shared.Frame)
    defer free(frame)
    output := test.points * test.density
    layout := shared.picture_layout(output, .Window, f32(test.density))
    frame.layout = shared.layout_with_console(layout)
    tweak_toggle(panel, {.Sliders, .Times, .Fps})
    timing_add(&panel.timing, .Processor, FRAME_ROW, 20)
    tweak_update(panel, frame, {}, output, f32(test.density))
    testing.expect_value(t, panel.scale, test.scale)
    for sprite in panel.sprites {
      testing.expect(t, sprite.position.x >= 0)
      testing.expect(t, sprite.position.x + sprite.size.x <= f32(frame.layout.world.x))
      testing.expect(t, sprite.position.y + sprite.size.y <= f32(output.y))
    }
  }
}

@(test)
the_times_open_in_front_of_the_sliders_and_close_with_a_tap :: proc(t: ^testing.T) {
  panel := new(Tweak_Panel)
  defer free(panel)
  frame := new(shared.Frame)
  defer free(frame)
  output := [2]int{844, 390} * 3
  frame.layout = shared.layout_with_console(shared.picture_layout(output, .Window, 3))
  tweak_toggle(panel, {.Sliders})
  tweak_update(panel, frame, {}, output, 3)
  tweak_toggle(panel, {.Times})
  tweak_update(panel, frame, {}, output, 3)
  window := microui.Rect{}
  for root in panel.ui.root_list.items[:panel.ui.root_list.idx] {
    window = root.rect
  }
  corner := [2]f32{f32(window.x + window.w - 10), f32(window.y + 10)} * f32(panel.scale)
  tap := platform.Pointer {
    position = corner,
    pressed  = true,
    released = true,
  }
  tweak_aim(panel, tap)
  testing.expect(t, panel.hovered)
  tweak_update(panel, frame, tap, output, 3)
  testing.expect(t, !panel.timing.open)
  testing.expect(t, panel.open)
}

@(test)
the_fps_counter_counts_the_frames_and_takes_no_tap :: proc(t: ^testing.T) {
  panel := new(Tweak_Panel)
  defer free(panel)
  frame := new(shared.Frame)
  defer free(frame)
  output := [2]int{1280, 720}
  tweak_update(panel, frame, {}, output)
  testing.expect_value(t, len(panel.sprites), 0)
  tweak_toggle(panel, {.Fps})
  testing.expect_value(t, tweak_overlays(panel), shared.Overlays{.Fps})
  for _ in 0 ..< 60 {
    fps_add(&panel.fps, 1.0 / 60)
  }
  testing.expect_value(t, panel.fps.shown, 60)
  for _ in 0 ..< 60 {
    fps_add(&panel.fps, 1.0 / 30)
    fps_add(&panel.fps, 0)
  }
  testing.expect_value(t, panel.fps.shown, 30)
  tap := platform.Pointer {
    position = {640, 15},
    pressed  = true,
  }
  tweak_aim(panel, tap)
  tweak_update(panel, frame, tap, output)
  testing.expect(t, len(panel.sprites) > 1)
  testing.expect(t, !panel.hovered)
  tweak_toggle(panel, {.Fps})
  tweak_update(panel, frame, {}, output)
  testing.expect_value(t, len(panel.sprites), 0)
}

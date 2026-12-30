#+build !js
package main

import "core:testing"

import "../shared"
import "engine:platform"

@(private = "file")
MIDDLE :: [2]f32{240.5, 180.5}
@(private = "file")
ON_CONSOLE :: [2]f32{560.5, 170.5}

@(private = "file")
pointer_step :: proc(app: ^App, pointer: platform.Pointer) {
  input := platform.Window_Input {
    pointer = pointer,
  }
  drag_update(&app.drag, app.tweak.hovered, is_on_console(app, input.pointer), &input)
  app_update(app, input, {}, shared.TICK_SECONDS, LAYOUT)
}

@(test)
a_click_gives_one_order_to_the_rules :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  pointer_step(app, {position = MIDDLE, pressed = true, down = true})
  testing.expect_value(t, app.frame.order, shared.NO_ORDER)
  pointer_step(app, {position = MIDDLE, released = true})
  testing.expect(t, app.frame.order != shared.NO_ORDER)
  testing.expect_value(t, app.clock.order, app.frame.order)
  before := app.module.api.game_status(app.module.game).hash
  pointer_step(app, {position = MIDDLE})
  testing.expect_value(t, app.frame.order, shared.NO_ORDER)
  testing.expect_value(t, app.clock.order, shared.NO_ORDER)
  testing.expect(t, app.module.api.game_status(app.module.game).hash != before)
}

@(test)
a_drag_moves_the_camera_and_gives_no_order :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  pointer_step(app, {position = MIDDLE, pressed = true, down = true})
  center := app.frame.stage.center
  for step in 1 ..= 10 {
    pointer_step(app, {position = MIDDLE - {f32(step) * 4, 0}, motion = {-4, 0}, down = true})
  }
  testing.expect(t, app.frame.stage.center.x > center.x)
  pointer_step(app, {position = MIDDLE - {40, 0}, released = true})
  testing.expect_value(t, app.frame.order, shared.NO_ORDER)
  testing.expect_value(t, app.drag.way, 0)
}

@(test)
a_click_on_the_sliders_gives_no_order :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  app.tweak.hovered = true
  input := platform.Window_Input {
    pointer = {position = MIDDLE, pressed = true, released = true},
  }
  drag_update(&app.drag, app.tweak.hovered, is_on_console(app, input.pointer), &input)
  testing.expect(t, !app.drag.clicked)
}

@(test)
a_press_directly_after_a_fast_motion_is_a_click :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  pointer_step(app, {position = MIDDLE, motion = {400, 0}, pressed = true, down = true})
  pointer_step(app, {position = MIDDLE, released = true})
  testing.expect(t, app.frame.order != shared.NO_ORDER)
}

@(test)
a_drag_or_a_wheel_on_the_console_leaves_the_camera :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  pointer_step(app, {position = MIDDLE})
  center := app.frame.stage.center
  pointer_step(app, {position = ON_CONSOLE, pressed = true, down = true})
  for step in 1 ..= 10 {
    place := ON_CONSOLE - {f32(step) * 20, 0}
    pointer_step(app, {position = place, motion = {-20, 0}, down = true})
  }
  testing.expect_value(t, app.frame.stage.center, center)
  pointer_step(app, {position = MIDDLE, released = true})
  testing.expect_value(t, app.frame.order, shared.NO_ORDER)
  pointer_step(app, {position = ON_CONSOLE, wheel = 1})
  testing.expect_value(t, app.clock.zoom, 0)
}

@(test)
a_button_of_the_console_reaches_the_rules :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  pointer_step(app, {position = MIDDLE})
  sprites := len(app.frame.sprites)
  panel := [2]f32{480 + 82 + 20, 360 - 112 + 60 + 10}
  pointer_step(app, {position = panel, pressed = true, down = true})
  pointer_step(app, {position = panel, released = true})
  testing.expect_value(t, app.clock.pressed, shared.Actions{.Primary})
  pointer_step(app, {position = MIDDLE})
  testing.expect_value(t, app.clock.pressed, shared.Actions{})
  testing.expect(t, len(app.frame.sprites) > sprites + 20)
}

@(test)
only_the_edges_of_the_window_pan :: proc(t: ^testing.T) {
  size := [2]f32{f32(LAYOUT.pixels.x), f32(LAYOUT.pixels.y)}
  edge := f32(EDGE_WIDTH * LAYOUT.scale)
  Case :: struct {
    place, pan: [2]f32,
  }
  cases := [?]Case {
    {MIDDLE, {}},
    {{0, 100}, {-1, 0}},
    {{edge, 100}, {}},
    {{size.x - 1, 100}, {1, 0}},
    {{size.x - shared.CONSOLE_WIDTH * f32(LAYOUT.scale), 100}, {}},
    {{100, 0}, {0, -1}},
    {{100, size.y - 1}, {0, 1}},
    {{100, size.y + 1}, {}},
    {{-1, 100}, {}},
  }
  for test in cases {
    input := platform.Window_Input {
      pointer = {position = test.place, inside = true},
    }
    testing.expect_value(t, edge_pan(&input, false, LAYOUT), test.pan)
    testing.expect_value(t, edge_pan(&input, true, LAYOUT), [2]f32{})
    input.pointer.down = true
    testing.expect_value(t, edge_pan(&input, false, LAYOUT), [2]f32{})
    input.pointer.down = false
    input.touch = true
    testing.expect_value(t, edge_pan(&input, false, LAYOUT), [2]f32{})
    input.touch = false
    input.pointer.inside = false
    testing.expect_value(t, edge_pan(&input, false, LAYOUT), [2]f32{})
  }
}

@(test)
the_pointer_at_an_edge_pans_until_a_menu_opens :: proc(t: ^testing.T) {
  app := app_create(t, 7)
  defer app_destroy(app)
  at_edge := platform.Pointer {
    position = {1, 180},
    inside   = true,
  }
  pointer_step(app, {position = MIDDLE, inside = true})
  center := app.frame.stage.center
  for _ in 0 ..< 10 {
    pointer_step(app, at_edge)
  }
  testing.expect(t, app.frame.stage.center.x < center.x)
  app_update(app, {pressed = {.Menu}}, {}, shared.TICK_SECONDS, LAYOUT)
  testing.expect(t, app.frame.blocked)
  center = app.frame.stage.center
  for _ in 0 ..< 10 {
    pointer_step(app, at_edge)
  }
  testing.expect_value(t, app.frame.stage.center, center)
}

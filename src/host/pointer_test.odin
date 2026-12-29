#+build !js
package main

import "core:testing"

import "../shared"
import "engine:platform"

@(private = "file")
MIDDLE :: [2]f32{160.5, 90.5}

@(private = "file")
pointer_step :: proc(app: ^App, pointer: platform.Pointer) {
  input := platform.Window_Input {
    pointer = pointer,
  }
  drag_update(&app.drag, app.tweak.hovered, &input)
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
  drag_update(&app.drag, app.tweak.hovered, &input)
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

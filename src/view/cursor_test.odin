#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
cursors :: proc(frame: ^shared.Frame, kind: Cursor_Kind, active: bool) -> (count: int) {
  for sprite in frame.sprites {
    count += int(sprite.source == cursor_source(kind, active) && sprite.extent == CURSOR_EXTENT)
  }
  return count
}

@(private = "file")
hover_over :: proc(fixture: ^Fixture, hex: game.Hex, touch := false, down := false) {
  layout := shared.picture_layout({1280, 720}, .Window)
  rules := &fixture.rules
  rules.camera.value = game.hex_place(hex)
  rules.camera.previous = rules.camera.value
  eye := eye_take(rules, 0, shared.layout_with_console(layout))
  place := game.hex_place(hex)
  pixel := eye_canvas(&eye, {place.x, 0, place.y}) * eye.scale
  input := shared.View_Input {
    touch = touch,
    pointer = {position = pixel, inside = true, down = down},
  }
  fixture_update(fixture, input, layout, staged = false)
}

@(test)
the_cursor_is_active_only_where_an_order_works :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  rules := &fixture.rules
  orders := new(game.State)
  defer free(orders)
  active, dark := 0, 0
  for row := 0; row < game.ROWS; row += 3 {
    for column := 0; column < game.COLUMNS; column += 3 {
      hex := game.Hex{i16(column), i16(row)}
      cursor, shown := cursor_at(rules, hex)
      testing.expect(t, shown)
      orders^ = rules^
      game.state_step(orders, {order = game.order_of(hex)})
      worked := orders.orders > rules.orders || orders.changes > rules.changes
      testing.expectf(t, cursor.active == worked, "%v: %v", hex, cursor)
      active += int(cursor.active)
      dark += int(!cursor.active)
    }
  }
  testing.expect(t, active > 0 && dark > 0)
}

@(test)
the_cursor_is_one_sprite_on_the_hexagon :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  hover_over(fixture, {24, 44})
  testing.expect_value(t, cursors(&fixture.frame, .Walk, true), 1)
  hover_over(fixture, {33, 22})
  testing.expect_value(t, cursors(&fixture.frame, .Walk, false), 1)
  hover_over(fixture, game.LEVEL_SPOTS[.Pump].at)
  testing.expect_value(t, cursors(&fixture.frame, .Use, true), 1)
}

@(test)
the_goal_of_a_walk_has_no_mark :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  goal := game.LEVEL_SPOTS[.Pump].hex
  game.state_step(&fixture.rules, {order = game.order_of(goal)})
  testing.expect(t, fixture.rules.actors[game.PLAYER].goal != nil)
  fixture.rules.camera.value = game.hex_place(goal)
  fixture.rules.camera.previous = fixture.rules.camera.value
  fixture_update(fixture, staged = false)
  for kind in Cursor_Kind {
    testing.expect_value(t, cursors(&fixture.frame, kind, true), 0)
    testing.expect_value(t, cursors(&fixture.frame, kind, false), 0)
  }
}

@(test)
a_touch_shows_the_cursor_only_while_the_finger_is_down :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  hover_over(fixture, {24, 44}, touch = true, down = true)
  testing.expect_value(t, cursors(&fixture.frame, .Walk, true), 1)
  hover_over(fixture, {24, 44}, touch = true)
  testing.expect_value(t, cursors(&fixture.frame, .Walk, true), 0)
}

@(test)
a_hexagon_has_the_size_of_its_sprite :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for resolution in shared.Resolution {
    fixture.rules.resolution = resolution
    eye := eye_take(&fixture.rules, 0, shared.picture_layout({1280, 720}, .Window))
    size := eye_hexagon(&eye)
    testing.expect(t, abs(size.x - CURSOR_EXTENT.x) < 0.01 && abs(size.y - CURSOR_EXTENT.y) < 0.01)
  }
}

@(test)
the_arrow_replaces_the_pointer_and_is_dark_at_the_limit :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  layout := shared.picture_layout({1280, 720}, .Window)
  atlas := atlas_size(t)
  sides := [?]f32{-1, 0, 1}
  for x in sides {
    for y in sides {
      pan := [2]f32{x, y}
      input := shared.View_Input {
        pan = pan,
        pointer = {position = {640, 360} * (pan + 1), inside = true},
      }
      fixture_update(fixture, input, layout, staged = false)
      last := fixture.frame.sprites[len(fixture.frame.sprites) - 1]
      shown := last.source == arrow_source(pan) && last.extent == ARROW_EXTENT
      testing.expect_value(t, shown, pan != {})
      testing.expect_value(t, fixture.frame.hides_pointer, pan != {})
      testing.expect_value(t, layout_fault(&fixture.frame.picture, atlas), "")
    }
  }
  input := shared.View_Input {
    pan = {1, 0},
  }
  fixture_update(fixture, input, layout, staged = false)
  testing.expect_value(
    t,
    fixture.frame.sprites[len(fixture.frame.sprites) - 1].color,
    shared.WHITE,
  )
  fixture.rules.camera.target = game.CAMERA_LIMIT
  fixture_update(fixture, input, layout, staged = false)
  testing.expect_value(t, fixture.frame.sprites[len(fixture.frame.sprites) - 1].color, ARROW_DARK)
  fixture.rules.turning = true
  fixture_update(fixture, input, layout, staged = false)
  testing.expect(t, !fixture.frame.hides_pointer)
  fixture.rules.turning = false
  input.pressed = {.Menu}
  fixture_update(fixture, input, layout, staged = false)
  testing.expect(t, !fixture.frame.hides_pointer)
}

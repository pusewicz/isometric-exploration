package view

import "core:math/linalg"

import "../game"
import "../shared"

CURSOR_ORIGIN :: [2]f32{16, 0}
CURSOR_EXTENT :: [2]f32{32, 16}
ARROW_ORIGIN :: [2]f32{112, 16}
ARROW_EXTENT :: [2]f32{14, 14}
ARROW_DARK :: shared.Color{0.42, 0.42, 0.42, 1}

Cursor_Kind :: enum {
  Walk,
  Use,
}

Cursor :: struct {
  kind:   Cursor_Kind,
  active: bool,
  hex:    game.Hex,
}

cursor_draw :: proc(rules: ^game.State, eye: ^Eye, hover: Maybe(game.Hex), frame: ^shared.Frame) {
  if eye.bent || rules.exhibit != .None {
    return
  }
  if goal, walking := rules.actors[game.PLAYER].goal.?; walking {
    cursor_place(eye, {.Walk, true, goal}, frame)
  }
  hex := hover.? or_else game.Hex{-1, -1}
  if cursor, ok := cursor_at(rules, hex); ok {
    cursor_place(eye, cursor, frame)
  }
}

cursor_at :: proc(rules: ^game.State, hex: game.Hex) -> (cursor: Cursor, ok: bool) {
  if !game.hex_is_inside(hex) {
    return {}, false
  }
  cursor.hex = hex
  if rules.fight.phase != .Quiet {
    offer := game.fight_offer(rules, hex)
    cursor.kind = .Use if offer.kind == .Shoot else .Walk
    cursor.active = offer.refusal == .None
    return cursor, offer.refusal != .Busy && offer.refusal != .Here
  }
  cursor.active = game.order_is_possible(rules, hex)
  if game.cat_is_at(rules, hex) {
    cursor.kind = .Use
    return cursor, true
  }
  if _, spot, found := game.order_target(rules, hex); found {
    if kind, used := spot.?; used {
      cursor.kind = .Use
      cursor.hex = game.LEVEL_SPOTS[kind].hex
    }
  }
  return cursor, true
}

cursor_source :: proc(kind: Cursor_Kind, active: bool) -> [2]f32 {
  return CURSOR_ORIGIN + {f32(int(kind) * 2 + int(active)) * CURSOR_EXTENT.x, 0}
}

arrow_source :: proc(pan: [2]f32) -> [2]f32 {
  return ARROW_ORIGIN + (linalg.sign(pan) + 1) * ARROW_EXTENT
}

arrow_draw :: proc(rules: ^game.State, input: ^shared.View_Input, frame: ^shared.Frame) {
  if input.pan == {} || frame.blocked || rules.turning || rules.exhibit != .None {
    return
  }
  place := input.pointer.position / f32(frame.layout.scale) - ARROW_EXTENT / 2
  shared.frame_sprite(
    frame,
    {
      position = linalg.clamp(linalg.floor(place), 0, shared.picture_size(frame) - ARROW_EXTENT),
      size = ARROW_EXTENT,
      source = arrow_source(input.pan),
      extent = ARROW_EXTENT,
      color = shared.WHITE if game.camera_can_pan(rules, input.pan) else ARROW_DARK,
    },
  )
  frame.hides_pointer = true
}

@(private = "file")
cursor_place :: proc(eye: ^Eye, cursor: Cursor, frame: ^shared.Frame) {
  place := game.hex_place(cursor.hex)
  size := eye_hexagon(eye)
  corner := eye_canvas(eye, {place.x, 0, place.y}) - size / 2
  corner = linalg.floor(corner * eye.scale + 0.5) / eye.scale
  low := linalg.max(corner, [2]f32{})
  high := linalg.min(corner + size, shared.world_canvas(frame))
  if low.x >= high.x || low.y >= high.y {
    return
  }
  texels := CURSOR_EXTENT / size
  shared.frame_sprite(
    frame,
    {
      position = low,
      size = high - low,
      source = cursor_source(cursor.kind, cursor.active) + (low - corner) * texels,
      extent = (high - low) * texels,
      color = shared.WHITE,
    },
  )
}

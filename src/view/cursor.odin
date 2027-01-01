package view

import "core:math/linalg"

import "../../build/atlas"
import "../game"
import "../shared"

CURSOR_EXTENT :: atlas.CURSOR_WALK.size
ARROW_EXTENT :: atlas.ARROW_UP.size
ARROW_DARK :: shared.Color{0.42, 0.42, 0.42, 1}

Cursor_Kind :: enum {
  Walk,
  Use,
}

@(rodata)
CURSORS := [Cursor_Kind][2]Box {
  .Walk = {atlas.CURSOR_WALK_DARK, atlas.CURSOR_WALK},
  .Use  = {atlas.CURSOR_USE_DARK, atlas.CURSOR_USE},
}

@(rodata)
ARROWS := [3][3]Box {
  {atlas.ARROW_UP_LEFT, atlas.ARROW_UP, atlas.ARROW_UP_RIGHT},
  {atlas.ARROW_LEFT, {}, atlas.ARROW_RIGHT},
  {atlas.ARROW_DOWN_LEFT, atlas.ARROW_DOWN, atlas.ARROW_DOWN_RIGHT},
}

Cursor :: struct {
  kind:   Cursor_Kind,
  active: bool,
  hex:    game.Hex,
}

cursor_draw :: proc(
  rules: ^game.State,
  eye: ^Eye,
  hover: Maybe(game.Hex),
  input: ^shared.View_Input,
  frame: ^shared.Frame,
) {
  if eye.bent || rules.exhibit != .None || (input.touch && !input.pointer.down) {
    return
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
  if _, met := game.stranger_at(rules, hex); met || game.cat_is_at(rules, hex) {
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
  return CURSORS[kind][int(active)].position
}

arrow_source :: proc(pan: [2]f32) -> [2]f32 {
  side := linalg.sign(pan) + 1
  return ARROWS[int(side.y)][int(side.x)].position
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

@(private)
cursor_place :: proc(
  eye: ^Eye,
  cursor: Cursor,
  frame: ^shared.Frame,
  grown: f32 = 1,
  color := shared.WHITE,
) {
  place := game.hex_place(cursor.hex)
  size := eye_hexagon(eye) * grown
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
      color = color,
    },
  )
}

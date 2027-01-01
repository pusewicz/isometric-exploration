package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
FIGURE_HALF_WIDTH :: 0.4
FIGURE_HEIGHT :: 2.2
@(private = "file")
DOOR_BESIDE :: 2.1

Eye :: struct {
  size:   [2]f32,
  grid:   shared.Stage_Grid,
  scale:  f32,
  center: [2]f32,
  turn:   shared.Turn,
  bent:   bool,
}

eye_take :: proc(
  rules: ^game.State,
  fraction: f32,
  layout: shared.Picture_Layout,
  drag := [2]f32{},
  potato := false,
  shift := [2]f32{},
  shake := true,
) -> Eye {
  quake := bunker_quake(rules) + shift if shake else [2]f32{}
  return {
    size = {f32(layout.world.x), f32(layout.world.y)},
    grid = shared.stage_grid(layout.world, resolution_seen(rules, potato)),
    scale = f32(layout.scale),
    center = game.camera_between(rules, fraction, drag) + quake,
    turn = game.turn_between(rules, fraction),
    bent = max(rules.flight, rules.flight_previous) > 0,
  }
}

eye_canvas :: proc(eye: ^Eye, world: [3]f32) -> [2]f32 {
  return eye_grid(eye, world) * f32(eye.grid.step) / eye.scale
}

eye_hexagon :: proc(eye: ^Eye) -> [2]f32 {
  wide := f32(eye.grid.step) / shared.turn_unit(eye.grid, eye.turn) / eye.scale
  _, _, forward := shared.turn_axes(eye.turn)
  return {wide, wide * -forward.y * 2 / math.sqrt(f32(3))}
}

eye_hover :: proc(
  eye: ^Eye,
  rules: ^game.State,
  pointer: ^shared.View_Pointer,
) -> Maybe(game.Hex) {
  if !pointer.inside || eye.bent || rules.exhibit != .None {
    return nil
  }
  if pointer.position.x >= eye.size.x || pointer.position.y >= eye.size.y {
    return nil
  }
  pixel := linalg.floor(pointer.position / f32(eye.grid.step)) + 0.5
  if rules.fight.phase == .Fighting && is_on_figure(eye, rules, .Raider, pixel) {
    return rules.actors[.Raider].hex
  }
  if rules.fight.phase == .Quiet {
    for id in game.STRANGERS {
      stranger := &rules.actors[id]
      if stranger.activity != .Away && is_on_figure(eye, rules, id, pixel) {
        return stranger.hex
      }
    }
  }
  if rules.fight.phase == .Quiet && is_on_door(eye, pixel) {
    return game.LEVEL_SPOTS[.Door].at
  }
  ground := shared.grid_to_ground(eye.grid, eye.center, pixel)
  if eye.turn != {} {
    ground = shared.turn_to_ground(eye.grid, eye.turn, eye.center, pixel)
  }
  return game.hex_from_place(ground)
}

@(private = "file")
eye_grid :: proc(eye: ^Eye, world: [3]f32) -> [2]f32 {
  if eye.turn != {} {
    return shared.turn_to_grid(eye.grid, eye.turn, eye.center, world)
  }
  return shared.world_to_grid(eye.grid, eye.center, world)
}

@(private = "file")
is_on_figure :: proc(eye: ^Eye, rules: ^game.State, id: game.Actor_Id, pixel: [2]f32) -> bool {
  place := person_place(rules, id)
  feet := eye_grid(eye, {place.x, 0, place.y})
  head := eye_grid(eye, {place.x, figure_height(id), place.y})
  side := FIGURE_HALF_WIDTH / shared.turn_unit(eye.grid, eye.turn)
  return abs(pixel.x - feet.x) <= side && pixel.y >= head.y && pixel.y <= feet.y
}

@(private = "file")
is_on_door :: proc(eye: ^Eye, pixel: [2]f32) -> bool {
  door := game.LEVEL_DOOR
  side := door.high + linalg.normalize(door.high - door.low) * DOOR_BESIDE
  corners := [4][2]f32 {
    eye_grid(eye, {door.low.x, 0, door.low.y}),
    eye_grid(eye, {door.low.x, door.top, door.low.y}),
    eye_grid(eye, {side.x, door.top, side.y}),
    eye_grid(eye, {side.x, 0, side.y}),
  }
  for corner, index in corners {
    if linalg.cross(corners[(index + 1) % 4] - corner, pixel - corner) < 0 {
      return false
    }
  }
  return true
}

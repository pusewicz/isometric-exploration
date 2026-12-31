package shared

import "core:math"
import "core:math/linalg"

PIXELS_PER_UNIT :: 32
VIEW_LINES :: 360
VIEW_UNITS :: 15
UNIT_STEP :: 4
ROW_PIXELS :: 12
ROW_DEPTH :: 0.8660254
PITCH_SINE :: ROW_PIXELS / (PIXELS_PER_UNIT * ROW_DEPTH)
PITCH_COSINE :: 0.9013878
KEEP_UNITS :: 0.6
KEEP_REACH :: [2]f32{2 * KEEP_UNITS, 2 * KEEP_UNITS / PITCH_SINE}

Stage_Grid :: struct {
  step:    int,
  visible: [2]int,
  unit:    f32,
}

stage_grid :: proc(output: [2]int, resolution: Resolution) -> (grid: Stage_Grid) {
  normal := max((output.y + VIEW_LINES / 2) / VIEW_LINES, 1)
  switch resolution {
  case .Normal:
    grid.step = normal
  case .Fine:
    grid.step = (normal + 1) / 2
  case .Coarse:
    grid.step = normal * 2
  }
  grid.visible = (output + grid.step - 1) / grid.step
  steps := math.round(f32(grid.visible.y) / (VIEW_UNITS * UNIT_STEP))
  grid.unit = 1 / (max(steps, 1) * UNIT_STEP)
  return grid
}

world_to_grid :: proc(grid: Stage_Grid, center: [2]f32, world: [3]f32) -> [2]f32 {
  middle := [2]f32{f32(grid.visible.x / 2), f32(grid.visible.y / 2)}
  corner := grid_corner(grid, center)
  return(
    middle +
    {
        world.x / grid.unit - corner.x,
        (world.z * PITCH_SINE - world.y * PITCH_COSINE) / grid.unit - corner.y,
      } \
  )
}

grid_to_ground :: proc(grid: Stage_Grid, center: [2]f32, pixel: [2]f32) -> [2]f32 {
  middle := [2]f32{f32(grid.visible.x / 2), f32(grid.visible.y / 2)}
  place := (pixel - middle + grid_corner(grid, center)) * grid.unit
  return {place.x, place.y / PITCH_SINE}
}

grid_corner :: proc(grid: Stage_Grid, center: [2]f32) -> [2]f32 {
  return {
    math.floor(center.x / grid.unit + 0.5),
    math.floor(center.y * PITCH_SINE / grid.unit + 0.5),
  }
}

turn_axes :: proc(turn: Turn) -> (right, up, forward: [3]f32) {
  pitch := math.asin(f32(PITCH_SINE)) + turn.tilt
  away := [3]f32{-math.sin(turn.yaw), 0, -math.cos(turn.yaw)}
  right = {-away.z, 0, away.x}
  forward = away * math.cos(pitch) - {0, math.sin(pitch), 0}
  up = linalg.cross(right, forward)
  return right, up, forward
}

turn_unit :: proc(grid: Stage_Grid, turn: Turn) -> f32 {
  return grid.unit / math.pow(2, turn.zoom)
}

turn_to_grid :: proc(grid: Stage_Grid, turn: Turn, center: [2]f32, world: [3]f32) -> [2]f32 {
  right, up, _ := turn_axes(turn)
  middle := [2]f32{f32(grid.visible.x), f32(grid.visible.y)} / 2
  offset := world - {center.x, 0, center.y}
  return(
    middle +
    [2]f32{linalg.dot(offset, right), -linalg.dot(offset, up)} / turn_unit(grid, turn) \
  )
}

turn_to_ground :: proc(grid: Stage_Grid, turn: Turn, center: [2]f32, pixel: [2]f32) -> [2]f32 {
  right, up, forward := turn_axes(turn)
  middle := [2]f32{f32(grid.visible.x), f32(grid.visible.y)} / 2
  offset := (pixel - middle) * turn_unit(grid, turn)
  place := [3]f32{center.x, 0, center.y} + right * offset.x - up * offset.y
  ground := place - forward * (place.y / forward.y)
  return {ground.x, ground.z}
}

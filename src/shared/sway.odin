package shared

MAX_HANGERS :: 8
CLOTHS :: 2
CLOTH_COLUMNS :: 7
CLOTH_ROWS :: 5
CLOTH_POINTS :: CLOTH_COLUMNS * CLOTH_ROWS
CLOTH_CUSTOM :: 100

Cloth :: struct {
  low:     [2]f32,
  size:    [2]f32,
  offsets: [CLOTH_POINTS][3]f32,
}

Physics_Scene :: struct {
  gravity:  f32,
  hangers:  [dynamic; MAX_HANGERS]Hanger,
  cloths:   [CLOTHS][CLOTH_POINTS][3]f32,
  fastened: [CLOTHS]bit_set[0 ..< CLOTH_POINTS;u64],
}

Hanger :: struct {
  hook:   [3]f32,
  length: f32,
  radius: f32,
}

Physics_Wind :: struct {
  hangers: [MAX_HANGERS][3]f32,
  cloths:  [CLOTHS][CLOTH_POINTS][3]f32,
}

Physics_Poses :: struct {
  hangers: [MAX_HANGERS][3]f32,
  cloths:  [CLOTHS][CLOTH_POINTS][3]f32,
}

Physics :: struct {
  world: rawptr,
  start: proc(world: rawptr, scene: ^Physics_Scene),
  step:  proc(world: rawptr, wind: ^Physics_Wind, seconds: f32),
  poses: proc(world: rawptr, poses: ^Physics_Poses),
  empty: proc(world: rawptr, gravity: f32),
  block: proc(world: rawptr, wall: Spill_Wall),
  spill: proc(world: rawptr, drop: Drop),
  fly:   proc(world: rawptr, seconds: f32, spill: ^Spill),
}

package shared

MIST_COLUMNS :: 96
MIST_ROWS :: 140
MIST_CELLS :: MIST_COLUMNS * MIST_ROWS
MIST_SIZE :: [2]int{MIST_COLUMNS, MIST_ROWS}
MIST_CELL :: 0.5
MIST_NORTH :: 14.0
MIST_DENSEST :: 2.0

Mist :: struct {
  amount: f32,
  height: f32,
  drift:  [2]f32,
  cells:  [MIST_CELLS][4]u8,
}

mist_corner :: proc() -> [2]f32 {
  return {-f32(MIST_SIZE.x) * MIST_CELL / 2, -(f32(MIST_SIZE.y) * MIST_CELL + MIST_NORTH) / 2}
}

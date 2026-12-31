package shared

GAS_SIDE :: 72
GAS_CELLS :: GAS_SIDE * GAS_SIDE
GAS_CELL :: 0.16
GAS_WIDTH :: GAS_SIDE * GAS_CELL

Gas :: struct {
  power:  f32,
  corner: [2]f32,
  cells:  [GAS_CELLS][4]u8,
}

package shared

FIRE_COLUMNS :: 40
FIRE_ROWS :: 64
FIRE_CELLS :: FIRE_COLUMNS * FIRE_ROWS
FIRE_SIZE :: [2]int{FIRE_COLUMNS, FIRE_ROWS}
FIRE_CELL :: 0.04

Fire :: struct {
  lit:   bool,
  cells: [FIRE_CELLS][4]u8,
}

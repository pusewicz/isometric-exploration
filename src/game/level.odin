package game

Spot_Kind :: enum u8 {
  Brazier,
  Pump,
  Bench,
  Lamp,
  Bell,
}

Spot :: struct {
  hex:    Hex,
  facing: Direction,
  at:     Hex,
  reach:  int,
}

Start :: struct {
  hex:    Hex,
  facing: Direction,
}

BLOCKED :: '#'
INDOOR :: 'o'

#assert(len(LEVEL_CELLS) == ROWS)

level_is_open :: proc(hex: Hex) -> bool {
  return hex_is_inside(hex) && LEVEL_CELLS[hex.row][hex.column] != BLOCKED
}

level_is_indoor :: proc(hex: Hex) -> bool {
  return hex_is_inside(hex) && LEVEL_CELLS[hex.row][hex.column] == INDOOR
}

level_spot :: proc(hex: Hex) -> (kind: Spot_Kind, ok: bool) {
  best := max(int)
  for spot, candidate in LEVEL_SPOTS {
    distance := hex_distance(hex, spot.at)
    if distance <= spot.reach && distance < best {
      best = distance
      kind = candidate
      ok = true
    }
  }
  return kind, ok
}

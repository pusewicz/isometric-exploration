package game

Spot_Kind :: enum u8 {
  Brazier,
  Pump,
  Bench,
  Lamp,
  Bell,
  Radio,
  Door,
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

TALL :: '#'
LOW :: 'x'
WATER :: '~'
INDOOR :: 'o'

#assert(len(LEVEL_CELLS) == ROWS)

level_is_open :: proc(hex: Hex) -> bool {
  return hex_is_inside(hex) && !level_is_tall(hex) && !level_is_low(hex) && !level_is_water(hex)
}

level_is_tall :: proc(hex: Hex) -> bool {
  return !hex_is_inside(hex) || LEVEL_CELLS[hex.row][hex.column] == TALL
}

level_is_low :: proc(hex: Hex) -> bool {
  return hex_is_inside(hex) && LEVEL_CELLS[hex.row][hex.column] == LOW
}

level_is_water :: proc(hex: Hex) -> bool {
  return hex_is_inside(hex) && LEVEL_CELLS[hex.row][hex.column] == WATER
}

level_room :: proc(hex: Hex) -> int {
  room := 0
  for direction in Direction {
    room += int(level_is_open(hex_next(hex, direction)))
  }
  return room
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

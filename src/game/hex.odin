package game

import "core:math"

import "../shared"

EAST_COLUMNS :: 15
COLUMNS :: 48 + EAST_COLUMNS
MIDDLE_COLUMN :: 24
NORTH_ROWS :: 40
SOUTH_ROWS :: 24
ROWS :: NORTH_ROWS + 64 + SOUTH_ROWS
MIDDLE_ROW :: NORTH_ROWS + 32

Direction :: enum u8 {
  North_East,
  East,
  South_East,
  South_West,
  West,
  North_West,
}

Hex :: struct {
  column: i16,
  row:    i16,
}

hex_is_inside :: proc(hex: Hex) -> bool {
  return hex.column >= 0 && hex.column < COLUMNS && hex.row >= 0 && hex.row < ROWS
}

hex_index :: proc(hex: Hex) -> int {
  return int(hex.row) * COLUMNS + int(hex.column)
}

hex_at :: proc(index: int) -> Hex {
  return {i16(index % COLUMNS), i16(index / COLUMNS)}
}

hex_next :: proc(hex: Hex, direction: Direction) -> Hex {
  odd := hex.row & 1
  switch direction {
  case .North_East:
    return {hex.column + odd, hex.row - 1}
  case .East:
    return {hex.column + 1, hex.row}
  case .South_East:
    return {hex.column + odd, hex.row + 1}
  case .South_West:
    return {hex.column + odd - 1, hex.row + 1}
  case .West:
    return {hex.column - 1, hex.row}
  case .North_West:
    return {hex.column + odd - 1, hex.row - 1}
  }
  return hex
}

hex_distance :: proc(a, b: Hex) -> int {
  first := a.column - (a.row - (a.row & 1)) / 2
  second := b.column - (b.row - (b.row & 1)) / 2
  across := first - second
  down := a.row - b.row
  return int(abs(across) + abs(down) + abs(across + down)) / 2
}

hex_place :: proc(hex: Hex) -> [2]f32 {
  return {
    f32(hex.column) + 0.5 * f32(hex.row & 1) - MIDDLE_COLUMN,
    f32(hex.row - MIDDLE_ROW) * shared.ROW_DEPTH,
  }
}

hex_from_place :: proc(place: [2]f32) -> Hex {
  guess := int(math.floor(place.y / shared.ROW_DEPTH + 0.5)) + MIDDLE_ROW
  best: Hex
  nearest := max(f32)
  for row in guess - 1 ..= guess + 1 {
    column := int(math.floor(place.x + MIDDLE_COLUMN - 0.5 * f32(row & 1) + 0.5))
    offset := hex_place({i16(column), i16(row)}) - place
    distance := offset.x * offset.x + offset.y * offset.y
    if distance < nearest {
      nearest = distance
      best = {i16(column), i16(row)}
    }
  }
  return best
}

direction_towards :: proc(from, to: Hex) -> Direction {
  offset := hex_place(to) - hex_place(from)
  best := Direction.East
  largest := min(f32)
  for direction in Direction {
    step := direction_step(direction)
    along := step.x * offset.x + step.y * offset.y
    if along > largest {
      largest = along
      best = direction
    }
  }
  return best
}

direction_step :: proc(direction: Direction) -> [2]f32 {
  switch direction {
  case .North_East:
    return {0.5, -shared.ROW_DEPTH}
  case .East:
    return {1, 0}
  case .South_East:
    return {0.5, shared.ROW_DEPTH}
  case .South_West:
    return {-0.5, shared.ROW_DEPTH}
  case .West:
    return {-1, 0}
  case .North_West:
    return {-0.5, -shared.ROW_DEPTH}
  }
  return {}
}

RUN_ORDER :: shared.Order(1 << 31)

order_of :: proc(hex: Hex, runs := false) -> shared.Order {
  if !hex_is_inside(hex) {
    return shared.NO_ORDER
  }
  order := shared.Order(hex_index(hex) + 1)
  return order | RUN_ORDER if runs else order
}

order_runs :: proc(order: shared.Order) -> bool {
  return order & RUN_ORDER != 0
}

order_of_row :: proc(row: Row) -> shared.Order {
  return shared.Order(COLUMNS * ROWS + 1 + int(row))
}

order_row :: proc(order: shared.Order) -> (row: Row, ok: bool) {
  index := int(order) - COLUMNS * ROWS - 1
  if index < 0 || index >= len(Row) {
    return {}, false
  }
  return Row(index), true
}

order_of_time :: proc(minute: int) -> shared.Order {
  return order_of_row(Row(len(Row))) + shared.Order(clamp(minute, 0, DAY_MINUTES - 1))
}

order_time :: proc(order: shared.Order) -> (minute: int, ok: bool) {
  first := order_of_time(0)
  if order < first || order >= first + DAY_MINUTES {
    return 0, false
  }
  return int(order - first), true
}

order_of_day :: proc(day: int) -> shared.Order {
  return order_of_time(0) + DAY_MINUTES + shared.Order(clamp(day, 0, YEAR_DAYS))
}

order_day :: proc(order: shared.Order) -> (day: int, ok: bool) {
  first := order_of_day(0)
  if order < first || order > first + YEAR_DAYS {
    return 0, false
  }
  return int(order - first), true
}

order_of_reply :: proc(row: int) -> shared.Order {
  return order_of_day(YEAR_DAYS) + 1 + shared.Order(row)
}

order_reply :: proc(order: shared.Order) -> (row: int, ok: bool) {
  first := order_of_reply(0)
  if order < first || order >= first + MOST_REPLIES {
    return 0, false
  }
  return int(order - first), true
}

order_hex :: proc(order: shared.Order) -> (hex: Hex, ok: bool) {
  index := int(order &~ RUN_ORDER) - 1
  if index < 0 || index >= COLUMNS * ROWS {
    return {}, false
  }
  return hex_at(index), true
}

package game

Sight :: struct {
  clear: bool,
  cover: bool,
}

sight_between :: proc(from, target: Hex) -> Sight {
  first, last := from, target
  if hex_index(first) > hex_index(last) {
    first, last = last, first
  }
  sight := Sight {
    clear = true,
  }
  start := hex_place(first)
  line := hex_place(last) - start
  steps := hex_distance(first, last)
  for step in 1 ..< steps {
    hex := hex_from_place(start + line * (f32(step) / f32(steps)))
    if level_is_tall(hex) {
      return {}
    }
    if level_is_low(hex) && hex_distance(hex, target) == 1 {
      sight.cover = true
    }
  }
  return sight
}

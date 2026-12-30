#+build !js
#+build !freestanding
package game

import "core:testing"

@(private = "file")
plain_distance :: proc(open, others: ^Board, from, goal: Hex) -> int {
  if from == goal {
    return 0
  }
  if !board_has(open, goal) || board_has(others, goal) || !board_has(open, from) {
    return -1
  }
  distances: [COLUMNS * ROWS]int
  queue: [COLUMNS * ROWS]Hex
  queue[0] = goal
  distances[hex_index(goal)] = 1
  count := 1
  for index := 0; index < count; index += 1 {
    hex := queue[index]
    if hex == from {
      steps := distances[hex_index(hex)] - 1
      return steps if steps <= PATH_LIMIT else -1
    }
    for direction in Direction {
      next := hex_next(hex, direction)
      if !board_has(open, next) || distances[hex_index(next)] != 0 {
        continue
      }
      if next != from && board_has(others, next) {
        continue
      }
      distances[hex_index(next)] = distances[hex_index(hex)] + 1
      queue[count] = next
      count += 1
    }
  }
  return -1
}

@(test)
paths_are_as_short_as_those_of_a_plain_search :: proc(t: ^testing.T) {
  open := board_open()
  random := Random{11}
  found := 0
  for round in 0 ..< 3000 {
    others: Board
    for _ in 0 ..< round % 900 {
      board_add(&others, hex_at(random_below(&random, COLUMNS * ROWS)))
    }
    from := hex_at(random_below(&random, COLUMNS * ROWS))
    goal := hex_at(random_below(&random, COLUMNS * ROWS))
    path: Path
    ok := path_search(&open, &others, from, goal, &path)
    steps := plain_distance(&open, &others, from, goal)
    if !testing.expectf(
      t,
      ok == (steps >= 0) && (!ok || len(path) == steps),
      "%v to %v",
      from,
      goal,
    ) {
      return
    }
    if !ok {
      continue
    }
    found += 1
    way := way_pack(&path)
    hex := from
    for direction, index in path {
      testing.expect_value(t, way_step(&way, index), direction)
      hex = hex_next(hex, direction)
      if !testing.expect(t, board_has(&open, hex) && !board_has(&others, hex)) {
        return
      }
    }
    testing.expect_value(t, hex, goal)
  }
  testing.expect(t, found > 500)
}

@(test)
the_board_of_the_level_has_all_open_hexagons :: proc(t: ^testing.T) {
  open := board_open()
  for index in 0 ..< COLUMNS * ROWS {
    hex := hex_at(index)
    testing.expect_value(t, board_has(&open, hex), level_is_open(hex))
  }
}

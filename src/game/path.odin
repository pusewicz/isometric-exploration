package game

import "base:intrinsics"
import "core:simd"

PATH_LIMIT :: 160

Path :: [dynamic; PATH_LIMIT]Direction

Way :: [PATH_WORDS]u64

@(private = "file")
STEPS_PER_WORD :: 21
@(private = "file")
STEP_BITS :: 3
@(private = "file")
PATH_WORDS :: (PATH_LIMIT + STEPS_PER_WORD - 1) / STEPS_PER_WORD

way_pack :: proc(path: ^Path) -> (way: Way) {
  for direction, index in path {
    way[index / STEPS_PER_WORD] |= u64(direction) << uint(index % STEPS_PER_WORD * STEP_BITS)
  }
  return way
}

way_step :: proc(way: ^Way, index: int) -> Direction {
  return Direction(way[index / STEPS_PER_WORD] >> uint(index % STEPS_PER_WORD * STEP_BITS) & 7)
}

@(private = "file")
LANES :: 4
@(private = "file")
Lanes :: #simd[LANES]u64
@(private = "file")
EVEN_ROWS :: Lanes{max(u64), 0, max(u64), 0}
@(private = "file")
GROUPS :: ROWS / LANES

#assert(ROWS % LANES == 0)

@(private = "file")
Wave :: struct {
  low, high: int,
  rows:      [ROWS + 2 * LANES]u64,
}

@(private = "file")
wave_lanes :: #force_inline proc(wave: ^Wave, group: int, offset := 0) -> Lanes {
  return intrinsics.unaligned_load((^Lanes)(&wave.rows[(group + 1) * LANES + offset]))
}

@(private = "file")
wave_put :: #force_inline proc(wave: ^Wave, group: int, cells: Lanes) {
  intrinsics.unaligned_store((^Lanes)(&wave.rows[(group + 1) * LANES]), cells)
}

path_find :: proc(state: ^State, from, goal: Hex, walker: Actor_Id, path: ^Path) -> bool {
  others := board_others(state, walker)
  return path_search(&state.open, &others, from, goal, path)
}

path_search :: proc(open, others: ^Board, from, goal: Hex, path: ^Path) -> bool {
  clear(path)
  if from == goal {
    return true
  }
  if !board_has(open, goal) || board_has(others, goal) || !board_has(open, from) {
    return false
  }
  free: Board
  for &cells, row in free {
    cells = open[row] &~ others[row]
  }
  board_add(&free, from)
  board_remove(&free, goal)
  waves: [PATH_LIMIT + 1]Wave = ---
  group := int(goal.row / LANES)
  waves[0].low = group
  waves[0].high = group
  for near in group - 1 ..= group + 1 {
    wave_put(&waves[0], near, {})
  }
  waves[0].rows[goal.row + LANES] = 1 << uint(goal.column)
  length := 0
  for {
    if length == PATH_LIMIT {
      return false
    }
    last := &waves[length]
    length += 1
    next := &waves[length]
    next.low = max(last.low - 1, 0)
    next.high = min(last.high + 1, GROUPS - 1)
    wave_put(next, next.low - 1, {})
    wave_put(next, next.high + 1, {})
    if last.low > 0 {
      wave_put(last, last.low - 2, {})
    }
    if last.high < GROUPS - 1 {
      wave_put(last, last.high + 2, {})
    }
    found: Lanes
    for index in next.low ..= next.high {
      same := wave_lanes(last, index)
      beside := wave_lanes(last, index, -1) | wave_lanes(last, index, 1)
      leaning := (simd.shl(beside, 1) & EVEN_ROWS) | (simd.shr(beside, 1) &~ EVEN_ROWS)
      open_rows := (^Lanes)(&free[index * LANES])
      room := intrinsics.unaligned_load(open_rows)
      cells := (simd.shl(same, 1) | simd.shr(same, 1) | beside | leaning) & room
      wave_put(next, index, cells)
      intrinsics.unaligned_store(open_rows, room &~ cells)
      found |= cells
    }
    if simd.reduce_or(found) == 0 {
      return false
    }
    if wave_has(next, from) {
      break
    }
  }
  start := hex_place(from)
  line := hex_place(goal) - start
  hex := from
  for left := length - 1; left >= 0; left -= 1 {
    best := Direction.East
    smallest := max(f32)
    for direction in Direction {
      next := hex_next(hex, direction)
      if !wave_has(&waves[left], next) {
        continue
      }
      offset := hex_place(next) - start
      away := abs(offset.x * line.y - offset.y * line.x)
      if away < smallest {
        smallest = away
        best = direction
      }
    }
    append(path, best)
    hex = hex_next(hex, best)
  }
  return true
}

@(private = "file")
wave_has :: proc(wave: ^Wave, hex: Hex) -> bool {
  group := int(hex.row / LANES)
  return(
    hex_is_inside(hex) &&
    group >= wave.low &&
    group <= wave.high &&
    wave.rows[hex.row + LANES] >> uint(hex.column) & 1 != 0 \
  )
}

is_occupied :: proc(state: ^State, hex: Hex, except: Actor_Id) -> bool {
  for index in 0 ..< actor_count(state) {
    id := Actor_Id(index)
    actor := actor_at(state, id)
    if id != except &&
       !(id == .Cart && except == .Peddler) &&
       actor.activity not_in OUT_OF_PLAY &&
       (actor.hex == hex || (actor.activity in MOVING && actor_next(actor) == hex)) {
      return true
    }
  }
  return false
}

path_goal :: proc(open, others: ^Board, from, wanted: Hex) -> (goal: Hex, ok: bool) {
  if !board_has(open, wanted) {
    return {}, false
  }
  if !board_has(others, wanted) {
    return wanted, true
  }
  best := max(int)
  for direction in Direction {
    next := hex_next(wanted, direction)
    distance := hex_distance(from, next)
    if board_has(open, next) && !board_has(others, next) && distance < best {
      best = distance
      goal = next
      ok = true
    }
  }
  return goal, ok
}

NOT_REACHED :: max(u8)

Reach :: [COLUMNS * ROWS]u8

reach_find :: proc(state: ^State, id: Actor_Id, limit: int, reach: ^Reach) {
  for &steps in reach {
    steps = NOT_REACHED
  }
  others := board_others(state, id)
  start := hex_index(actor_at(state, id).hex)
  queue: [COLUMNS * ROWS]u16
  queue[0] = u16(start)
  reach[start] = 0
  count := 1
  for index := 0; index < count; index += 1 {
    steps := reach[queue[index]]
    if int(steps) >= limit {
      return
    }
    for direction in Direction {
      next := hex_next(hex_at(int(queue[index])), direction)
      if !board_has(&state.open, next) ||
         reach[hex_index(next)] != NOT_REACHED ||
         board_has(&others, next) {
        continue
      }
      reach[hex_index(next)] = steps + 1
      queue[count] = u16(hex_index(next))
      count += 1
    }
  }
}

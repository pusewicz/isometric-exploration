package game

PATH_LIMIT :: 160

Path :: [dynamic; PATH_LIMIT]Direction

@(private = "file")
FAR :: max(u16)

path_find :: proc(state: ^State, from, goal: Hex, walker: Actor_Id, path: ^Path) -> bool {
  clear(path)
  if from == goal {
    return true
  }
  if !level_is_open(goal) || is_occupied(state, goal, walker) {
    return false
  }
  distances: [COLUMNS * ROWS]u16
  queue: [COLUMNS * ROWS]u16
  for &distance in distances {
    distance = FAR
  }
  distances[hex_index(goal)] = 0
  queue[0] = u16(hex_index(goal))
  count := 1
  for index := 0; index < count && distances[hex_index(from)] == FAR; index += 1 {
    hex := hex_at(int(queue[index]))
    for direction in Direction {
      next := hex_next(hex, direction)
      if !level_is_open(next) || distances[hex_index(next)] != FAR {
        continue
      }
      if next != from && is_occupied(state, next, walker) {
        continue
      }
      distances[hex_index(next)] = distances[hex_index(hex)] + 1
      queue[count] = u16(hex_index(next))
      count += 1
    }
  }
  if distances[hex_index(from)] == FAR || int(distances[hex_index(from)]) > PATH_LIMIT {
    return false
  }
  start := hex_place(from)
  line := hex_place(goal) - start
  hex := from
  for hex != goal {
    best := Direction.East
    smallest := max(f32)
    for direction in Direction {
      next := hex_next(hex, direction)
      if !hex_is_inside(next) || distances[hex_index(next)] != distances[hex_index(hex)] - 1 {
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

is_occupied :: proc(state: ^State, hex: Hex, except: Actor_Id) -> bool {
  for &actor, id in state.actors {
    if id != except &&
       actor.activity not_in OUT_OF_PLAY &&
       (actor.hex == hex || (actor.activity == .Walk && actor_next(&actor) == hex)) {
      return true
    }
  }
  return false
}

path_goal :: proc(state: ^State, from, wanted: Hex, walker: Actor_Id) -> (goal: Hex, ok: bool) {
  if level_is_open(wanted) && !is_occupied(state, wanted, walker) {
    return wanted, true
  }
  if !level_is_open(wanted) {
    return {}, false
  }
  best := max(int)
  for direction in Direction {
    next := hex_next(wanted, direction)
    distance := hex_distance(from, next)
    if level_is_open(next) && !is_occupied(state, next, walker) && distance < best {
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
  start := hex_index(state.actors[id].hex)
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
      if !level_is_open(next) ||
         reach[hex_index(next)] != NOT_REACHED ||
         is_occupied(state, next, id) {
        continue
      }
      reach[hex_index(next)] = steps + 1
      queue[count] = u16(hex_index(next))
      count += 1
    }
  }
}

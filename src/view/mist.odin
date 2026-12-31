package view

import "core:fmt"
import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
STEPS_PER_SECOND :: 10
@(private = "file")
STEP_TICKS :: shared.TICKS_PER_SECOND / STEPS_PER_SECOND
@(private = "file")
STEP_SECONDS :: f32(1) / STEPS_PER_SECOND
@(private = "file")
WARM_STEPS :: 8 * STEPS_PER_SECOND
@(private = "file")
LATE_STEPS :: STEPS_PER_SECOND
@(private = "file")
MAX_AREAS :: 12
@(private = "file")
YARD_MIST :: 0.8
@(private = "file")
YARD_COLOR :: 0.25
@(private = "file")
EVERYWHERE :: [4]f32{0, 0, 1000, 1000}
@(private = "file")
BORDER_HEXES :: 2

@(private = "file")
GUST_STEPS :: 60 * STEPS_PER_SECOND
@(private = "file")
DRAG :: 0.7
@(private = "file")
SPREAD :: 0.8
@(private = "file")
FASTEST :: 2.5
@(private = "file")
FEED :: 0.34
@(private = "file")
LOSS :: 0.16
@(private = "file")
INDOOR_LOSS :: 1.6
@(private = "file")
FIRE_LOSS :: 4.0
@(private = "file")
FIRE_REACH :: 4.2
@(private = "file")
GHOST_REACH :: 2.4
@(private = "file")
GHOST_LOSS :: 2.2
@(private = "file")
FLARE_REACH :: 6.5
@(private = "file")
STIR_REACH :: 1.5
@(private = "file")
STIR_LOSS :: 1.8
@(private = "file")
PERSON_FASTEST :: 6
@(private = "file")
STORM_WIND :: 1.6
@(private = "file")
RAIN_LOSS :: 0.14
@(private = "file")
BLAST_PLACES :: 3
@(private = "file")
BLAST_SPEED :: 5

@(private = "file")
PUFF_CELLS :: 5
@(private = "file")
PUFF_COLUMNS :: shared.MIST_COLUMNS / PUFF_CELLS + 2
@(private = "file")
PUFF_ROWS :: shared.MIST_ROWS / PUFF_CELLS + 2
@(private = "file")
PUFF_STEPS :: 6 * STEPS_PER_SECOND
@(private = "file")
PUFF_SALT :: 977

#assert(shared.TICKS_PER_SECOND % STEPS_PER_SECOND == 0)
#assert(shared.MIST_COLUMNS >= game.COLUMNS / shared.MIST_CELL)
#assert(shared.MIST_WEST == game.MIDDLE_COLUMN)
#assert(shared.MIST_NORTH >= game.MIDDLE_ROW * shared.ROW_DEPTH)
#assert(
  shared.MIST_ROWS * shared.MIST_CELL - shared.MIST_NORTH >=
  (game.ROWS - game.MIDDLE_ROW) * shared.ROW_DEPTH,
)

Mist_Cell :: struct {
  flow:    [2]f32,
  density: f32,
}

Mist :: struct {
  ready:  bool,
  step:   u64,
  now:    int,
  cells:  [2][shared.MIST_CELLS]Mist_Cell,
  feed:   [shared.MIST_CELLS]f32,
  stays:  [shared.MIST_CELLS]f32,
  loss:   [shared.MIST_CELLS]f32,
  closed: [shared.MIST_CELLS]bool,
  fire:   [2]f32,
  yard:   [4]f32,
  box:    [4]f32,
  turn:   [2]f32,
  rows:   [2]int,
  places: [game.ACTORS][2]f32,
  puffs:  [PUFF_COLUMNS * PUFF_ROWS]f32,
}

@(private)
mist_draw :: proc(c: ^Context, mist: ^Mist, rules: ^game.State) {
  if c.day.mist <= 0 && !yard_is_near(c.stage, rules) {
    mist.ready = false
    return
  }
  mist_follow(c, mist, rules)
  target := &c.stage.mist
  target.amount = knob(c, "Mist", "Amount", 1, 0, 3)
  target.height = knob(c, "Mist", "Height", 1.9, 0.2, 5)
  target.drift = WIND * c.stage.beat
  target.area = mist.box if c.day.mist <= 0 else EVERYWHERE
  target.turn = mist.turn
  target.color = c.day.mist + (1 - c.day.mist) * YARD_COLOR
  for &cell, index in mist.cells[mist.now] {
    part := clamp(cell.density / shared.MIST_DENSEST, 0, 1)
    part *= max(c.day.mist, mist.stays[index] * YARD_MIST)
    target.cells[index] = {u8(part * 255 + 0.5), 0, 0, 255}
  }
}

@(private)
mist_follow :: proc(c: ^Context, mist: ^Mist, rules: ^game.State) {
  step := rules.tick / STEP_TICKS
  if !mist.ready || step < mist.step || step - mist.step > LATE_STEPS {
    mist_start(c, mist, rules, step)
  }
  mist.rows = rows_moving(c, mist)
  for mist.step < step {
    mist.step += 1
    mist_blast(mist, rules)
    mist_step(mist, rules)
  }
}

@(private)
mist_at :: proc(mist: ^Mist, place: [2]f32) -> f32 {
  return sample(&mist.cells[mist.now], (place - shared.mist_corner()) / shared.MIST_CELL).density
}

@(private = "file")
mist_start :: proc(c: ^Context, mist: ^Mist, rules: ^game.State, step: u64) {
  mist^ = {}
  mist.ready = true
  fire := node_place(c, "mark_fire")
  mist.fire = fire.xz
  for index in 0 ..< game.actor_count(rules) {
    mist.places[index] = game.actor_place(game.actor_at(rules, game.Actor_Id(index)))
  }
  areas, yards: [dynamic; MAX_AREAS][3]f32
  areas_find(c, "zone_mist_%d", &areas)
  areas_find(c, "yard_fog_%d", &yards)
  mist.turn = {1, 0}
  if len(yards) > 1 {
    mist.turn = linalg.normalize(yards[1].xy - yards[0].xy)
  }
  side := [2]f32{-mist.turn.y, mist.turn.x}
  mist.yard = {max(f32), max(f32), min(f32), min(f32)}
  low, high := mist.yard.xy, mist.yard.zw
  for area in yards {
    mist.yard.xy = linalg.min(mist.yard.xy, area.xy - area.z)
    mist.yard.zw = linalg.max(mist.yard.zw, area.xy + area.z)
    at := [2]f32{linalg.dot(area.xy, mist.turn), linalg.dot(area.xy, side)}
    low, high = linalg.min(low, at - area.z), linalg.max(high, at + area.z)
  }
  middle := (low + high) / 2
  mist.box.xy = middle.x * mist.turn + middle.y * side
  mist.box.zw = (high - low) / 2
  for index in 0 ..< shared.MIST_CELLS {
    place := cell_place(index)
    hex := game.hex_from_place(place)
    mist.closed[index] = is_closed(hex)
    mist.loss[index] = INDOOR_LOSS if game.level_is_indoor(hex) else LOSS
    mist.stays[index] = areas_share(yards[:], place)
    mist.feed[index] = max(areas_share(areas[:], place), mist.stays[index])
    mist.cells[0][index] = {WIND, 0 if mist.closed[index] else mist.feed[index]}
  }
  mist.step = step
  mist.rows = rows_moving(c, mist)
  for warm in 0 ..< u64(WARM_STEPS) {
    mist.step = step + warm
    mist_step(mist, rules)
  }
  mist.step = step
}

@(private = "file")
rows_moving :: proc(c: ^Context, mist: ^Mist) -> [2]int {
  if c.day.mist > 0 {
    return {0, shared.MIST_ROWS}
  }
  corner := shared.mist_corner().y
  first := int(math.floor((mist.yard.y - corner) / shared.MIST_CELL))
  last := int(math.ceil((mist.yard.w - corner) / shared.MIST_CELL))
  return {clamp(first, 0, shared.MIST_ROWS), clamp(last, 0, shared.MIST_ROWS)}
}

@(private = "file")
areas_find :: proc(c: ^Context, format: string, areas: ^[dynamic; MAX_AREAS][3]f32) {
  for index in 0 ..< MAX_AREAS {
    buffer: [shared.PACK_NAME]u8
    node := shared.pack_node(&c.pack, fmt.bprintf(buffer[:], format, index)) or_break
    rows := shared.pack_rows(&c.pack.nodes[node])
    append(areas, [3]f32{rows[0].w, rows[2].w, linalg.length(rows[0].xyz)})
  }
}

@(private = "file")
areas_share :: proc(areas: [][3]f32, place: [2]f32) -> (share: f32) {
  for area in areas {
    away := linalg.distance(place, area.xy) / area.z
    share = max(share, 1 - math.smoothstep(f32(0.35), 1, away))
  }
  return share
}

@(private = "file")
is_closed :: proc(hex: game.Hex) -> bool {
  edge := min(hex.column, hex.row, game.COLUMNS - 1 - hex.column, game.ROWS - 1 - hex.row)
  return edge >= BORDER_HEXES && !game.level_is_open(hex) && !game.level_is_water(hex)
}

@(private = "file")
cell_place :: proc(index: int) -> [2]f32 {
  cell := [2]f32{f32(index % shared.MIST_COLUMNS), f32(index / shared.MIST_COLUMNS)}
  return shared.mist_corner() + (cell + 0.5) * shared.MIST_CELL
}

@(private = "file")
mist_step :: proc(mist: ^Mist, rules: ^game.State) {
  puffs_grow(mist)
  mist_push(mist, 1 + STORM_WIND * rules.sky.wind)
  for index in 0 ..< game.actor_count(rules) {
    place := game.actor_place(game.actor_at(rules, game.Actor_Id(index)))
    speed := (place - mist.places[index]) / STEP_SECONDS
    mist.places[index] = place
    if fast := linalg.length(speed); fast > 0 && fast < PERSON_FASTEST {
      mist_stir(mist, place, speed)
    }
  }
  mist_move(mist, RAIN_LOSS * rules.sky.rain)
  reach := f32(FLARE_REACH if game.is_flaring(rules) else FIRE_REACH)
  mist_dry(mist, mist.fire, reach, FIRE_LOSS)
  mist_dry(mist, ghost_at(mist.step * STEP_TICKS).place.xz, GHOST_REACH, GHOST_LOSS)
}

@(private = "file")
puffs_grow :: proc(mist: ^Mist) {
  age := int(mist.step / PUFF_STEPS)
  part := math.smoothstep(f32(0), 1, f32(mist.step % PUFF_STEPS) / PUFF_STEPS)
  for &puff, index in mist.puffs {
    old, new := random(index, PUFF_SALT + age), random(index, PUFF_SALT + age + 1)
    puff = math.lerp(old, new, part)
  }
}

@(private = "file")
mist_push :: proc(mist: ^Mist, strong: f32) {
  cells := &mist.cells[mist.now]
  turn := math.TAU * f32(mist.step % GUST_STEPS) / GUST_STEPS
  gust := 1 + 0.35 * math.sin(3 * turn) + 0.2 * math.sin(7 * turn)
  wind := (WIND * gust + [2]f32{-WIND.y, WIND.x} * 0.5 * math.sin(2 * turn)) * strong
  wide := shared.MIST_COLUMNS
  for row in mist.rows[0] ..< mist.rows[1] {
    up := -wide if row > 0 else 0
    down := wide if row < shared.MIST_ROWS - 1 else 0
    for column in 0 ..< wide {
      index := row * wide + column
      cell := &cells[index]
      if mist.closed[index] {
        cell.flow = {}
        continue
      }
      left := -1 if column > 0 else 0
      right := 1 if column < wide - 1 else 0
      slope := [2]f32 {
        cells[index + right].density - cells[index + left].density,
        cells[index + down].density - cells[index + up].density,
      }
      cell.flow += ((wind - cell.flow) * DRAG - slope * (SPREAD / shared.MIST_CELL)) * STEP_SECONDS
      cell.flow = linalg.clamp(cell.flow, -FASTEST, FASTEST)
      if mist.closed[index + left] {
        cell.flow.x = max(cell.flow.x, 0)
      }
      if mist.closed[index + right] {
        cell.flow.x = min(cell.flow.x, 0)
      }
      if mist.closed[index + up] {
        cell.flow.y = max(cell.flow.y, 0)
      }
      if mist.closed[index + down] {
        cell.flow.y = min(cell.flow.y, 0)
      }
    }
  }
}

@(private = "file")
cells_around :: proc(place: [2]f32, reach: f32) -> (low, high: [2]int) {
  middle := (place - shared.mist_corner()) / shared.MIST_CELL
  wide := reach / shared.MIST_CELL
  low = {int(math.floor(middle.x - wide)), int(math.floor(middle.y - wide))}
  high = {int(math.floor(middle.x + wide)), int(math.floor(middle.y + wide))}
  return linalg.max(low, [2]int{}), linalg.min(high, shared.MIST_SIZE - 1)
}

@(private = "file")
mist_stir :: proc(mist: ^Mist, place, speed: [2]f32) {
  cells := &mist.cells[mist.now]
  fast := linalg.length(speed)
  low, high := cells_around(place, STIR_REACH)
  for row in low.y ..= high.y {
    for column in low.x ..= high.x {
      index := row * shared.MIST_COLUMNS + column
      offset := cell_place(index) - place
      away := linalg.length(offset)
      if away >= STIR_REACH || mist.closed[index] {
        continue
      }
      power := math.smoothstep(f32(0), 1, 1 - away / STIR_REACH)
      aside := offset / max(away, shared.MIST_CELL / 2)
      cells[index].flow = linalg.lerp(cells[index].flow, speed * 0.6 + aside * fast * 0.7, power)
      cells[index].density *= 1 - power * min(fast * STIR_LOSS * STEP_SECONDS, 0.9)
    }
  }
}

@(private = "file")
mist_blast :: proc(mist: ^Mist, rules: ^game.State) {
  fight := &rules.fight
  if fight.shots == 0 || fight.shot.tick / STEP_TICKS + 1 != mist.step {
    return
  }
  from := game.hex_place(fight.shot.from)
  impact := impact_of(&fight.shot, fight.shots)
  for index in 1 ..= BLAST_PLACES {
    mist_stir(mist, from + impact.ahead * f32(index), impact.ahead * BLAST_SPEED)
  }
  mist_stir(mist, impact.at.xz, impact.ahead * BLAST_SPEED)
}

@(private = "file")
mist_dry :: proc(mist: ^Mist, place: [2]f32, reach, loss: f32) {
  cells := &mist.cells[mist.now]
  low, high := cells_around(place, reach)
  for row in low.y ..= high.y {
    for column in low.x ..= high.x {
      index := row * shared.MIST_COLUMNS + column
      power := max(1 - linalg.distance(cell_place(index), place) / reach, 0)
      cells[index].density *= 1 - min(power * loss * STEP_SECONDS, 1)
    }
  }
}

@(private = "file")
mist_move :: proc(mist: ^Mist, rain_loss: f32) {
  old := &mist.cells[mist.now]
  new := &mist.cells[1 - mist.now]
  wide := shared.MIST_COLUMNS
  for row in mist.rows[0] ..< mist.rows[1] {
    up := -wide if row > 0 else 0
    down := wide if row < shared.MIST_ROWS - 1 else 0
    for column in 0 ..< wide {
      index := row * wide + column
      left := -1 if column > 0 else 0
      right := 1 if column < wide - 1 else 0
      if mist.closed[index] {
        around := old[index + left].density + old[index + right].density
        around += old[index + up].density + old[index + down].density
        new[index] = {{}, around / 4}
        continue
      }
      flow := old[index].flow
      from := [2]f32{f32(column), f32(row)} + 0.5 - flow * (STEP_SECONDS / shared.MIST_CELL)
      moved := sample(old, from)
      growth :=
        old[index + right].flow.x -
        old[index + left].flow.x +
        old[index + down].flow.y -
        old[index + up].flow.y
      thin := clamp(1 - growth * (STEP_SECONDS / shared.MIST_CELL / 2), 0.7, 1.3)
      feed := mist.feed[index] * puff_at(mist, column, row) * FEED
      density :=
        moved.density * thin * (1 - (mist.loss[index] + rain_loss) * STEP_SECONDS) +
        feed * STEP_SECONDS
      new[index] = {moved.flow, clamp(density, 0, shared.MIST_DENSEST)}
    }
  }
  mist.now = 1 - mist.now
}

@(private = "file")
puff_at :: proc(mist: ^Mist, column, row: int) -> f32 {
  x, y := column / PUFF_CELLS, row / PUFF_CELLS
  part := [2]f32{f32(column % PUFF_CELLS), f32(row % PUFF_CELLS)} / PUFF_CELLS
  index := y * PUFF_COLUMNS + x
  top := math.lerp(mist.puffs[index], mist.puffs[index + 1], part.x)
  under := index + PUFF_COLUMNS
  bottom := math.lerp(mist.puffs[under], mist.puffs[under + 1], part.x)
  return 0.1 + 1.8 * math.lerp(top, bottom, part.y)
}

@(private = "file")
sample :: proc(cells: ^[shared.MIST_CELLS]Mist_Cell, at: [2]f32) -> Mist_Cell {
  wide, deep := shared.MIST_COLUMNS, shared.MIST_ROWS
  x := clamp(at.x - 0.5, 0, f32(wide - 1))
  y := clamp(at.y - 0.5, 0, f32(deep - 1))
  column, row := min(int(x), wide - 2), min(int(y), deep - 2)
  part := [2]f32{x - f32(column), y - f32(row)}
  index := row * wide + column
  a, b := &cells[index], &cells[index + 1]
  c, d := &cells[index + wide], &cells[index + wide + 1]
  top, bottom := 1 - part.y, part.y
  left, right := 1 - part.x, part.x
  return {
    flow = (a.flow * left + b.flow * right) * top + (c.flow * left + d.flow * right) * bottom,
    density = (a.density * left + b.density * right) * top +
    (c.density * left + d.density * right) * bottom,
  }
}

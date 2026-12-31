package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
SIDE :: shared.GAS_SIDE
@(private = "file")
CELL :: shared.GAS_CELL
@(private)
GAS_STEP_TICKS :: 6
@(private = "file")
STEP_SECONDS :: f32(GAS_STEP_TICKS) / shared.TICKS_PER_SECOND
@(private = "file")
WARM_STEPS :: 80
@(private = "file")
LATE_STEPS :: 10
@(private = "file")
WINDOW_MARGIN :: 2.6
@(private = "file")
PRESSURE_ROUNDS :: 8
@(private = "file")
SWIRL :: 1.2
@(private = "file")
DRAG :: 0.45
@(private = "file")
DRIFT :: 0.35
@(private = "file")
FASTEST :: 3.0
@(private = "file")
FADE :: 0.08
@(private = "file")
FADE_EVEN :: 0.02
@(private = "file")
COOL :: 0.22
@(private = "file")
FEED :: 8.0
@(private = "file")
FEED_REACH :: 0.45
@(private = "file")
FEED_PLACES :: 3
@(private = "file")
PULL :: 0.05
@(private = "file")
WAKE :: 2.6
@(private = "file")
WAKE_STEPS :: 18
@(private = "file")
DENSEST :: 1.6
@(private = "file")
FAINTEST :: 0.02
@(private = "file")
BOX_MARGIN :: 0.4
@(private = "file")
BOX_HEIGHT :: 2.1

#assert(shared.TICKS_PER_SECOND % GAS_STEP_TICKS == 0)
#assert(GAS_STEP_TICKS % (shared.TICKS_PER_SECOND / 30) == 0)

@(private = "file")
Gas_Cell :: struct {
  flow:    [2]f32,
  density: f32,
  heat:    f32,
}

Gas :: struct {
  ready:    bool,
  step:     u64,
  now:      int,
  first:    [2]int,
  place:    [2]f32,
  low:      [2]f32,
  high:     [2]f32,
  cells:    [2][shared.GAS_CELLS]Gas_Cell,
  pressure: [shared.GAS_CELLS]f32,
  scratch:  [shared.GAS_CELLS]f32,
}

@(private)
gas_draw :: proc(c: ^Context, gas: ^Gas, rules: ^game.State) {
  if !ghost_is_near(c.stage, rules) {
    gas.ready = false
    return
  }
  gas_follow(gas, rules.tick)
  if gas.low.x > gas.high.x {
    return
  }
  target := &c.stage.gas
  target.power = knob(c, "Ghost", "Mist", 1, 0, 3)
  target.corner = gas_corner(gas)
  for &cell, index in gas.cells[gas.now] {
    part := clamp(cell.density / DENSEST, 0, 1)
    fresh := clamp(cell.heat / max(cell.density, FAINTEST), 0, 1)
    target.cells[index] = {u8(part * 255 + 0.5), u8(fresh * 255 + 0.5), 0, 255}
  }
  box := &c.stage.ghost
  box.low = linalg.min(box.low, [3]f32{gas.low.x - BOX_MARGIN, 0, gas.low.y - BOX_MARGIN})
  box.high = linalg.max(
    box.high,
    [3]f32{gas.high.x + BOX_MARGIN, BOX_HEIGHT, gas.high.y + BOX_MARGIN},
  )
}

@(private)
gas_follow :: proc(gas: ^Gas, tick: u64) {
  step := tick / GAS_STEP_TICKS + WARM_STEPS
  if !gas.ready || step < gas.step || step - gas.step > LATE_STEPS {
    gas^ = {}
    gas.ready = true
    gas.step = step - WARM_STEPS
    gas.place = ghost_place(gas.step)
    gas.first = window_first(gas.place)
  }
  for gas.step < step {
    gas.step += 1
    gas_step(gas)
  }
}

@(private)
gas_amount :: proc(gas: ^Gas) -> (sum: f32) {
  for &cell in gas.cells[gas.now] {
    sum += cell.density * CELL * CELL
  }
  return sum
}

@(private = "file")
ghost_place :: proc(step: u64) -> [2]f32 {
  return ghost_at(max(step, WARM_STEPS) * GAS_STEP_TICKS - WARM_STEPS * GAS_STEP_TICKS).place.xz
}

@(private = "file")
window_first :: proc(middle: [2]f32) -> [2]int {
  corner := linalg.floor(middle / CELL) - SIDE / 2
  return {int(corner.x), int(corner.y)}
}

@(private = "file")
gas_corner :: proc(gas: ^Gas) -> [2]f32 {
  return [2]f32{f32(gas.first.x), f32(gas.first.y)} * CELL
}

@(private = "file")
gas_step :: proc(gas: ^Gas) {
  from := gas.place
  gas.place = ghost_place(gas.step)
  window_move(gas)
  swirl_add(gas)
  wake_add(gas, from)
  pressure_solve(gas)
  gas_move(gas)
}

@(private = "file")
window_move :: proc(gas: ^Gas) {
  shift: [2]int
  place := gas.place - gas_corner(gas)
  for value, axis in place {
    low, high := f32(WINDOW_MARGIN), f32(shared.GAS_WIDTH - WINDOW_MARGIN)
    if value < low {
      shift[axis] = int(math.floor((value - low) / CELL))
    } else if value > high {
      shift[axis] = int(math.ceil((value - high) / CELL))
    }
  }
  if shift == {} {
    return
  }
  gas.first += shift
  old, new := &gas.cells[gas.now], &gas.cells[1 - gas.now]
  for row in 0 ..< SIDE {
    for column in 0 ..< SIDE {
      index := row * SIDE + column
      from := [2]int{column, row} + shift
      inside := from.x >= 0 && from.x < SIDE && from.y >= 0 && from.y < SIDE
      new[index] = old[from.y * SIDE + from.x] if inside else {}
      gas.scratch[index] = gas.pressure[from.y * SIDE + from.x] if inside else 0
    }
  }
  gas.pressure = gas.scratch
  gas.now = 1 - gas.now
}

@(private = "file")
swirl_add :: proc(gas: ^Gas) {
  cells := &gas.cells[gas.now]
  for row in 1 ..< SIDE - 1 {
    for column in 1 ..< SIDE - 1 {
      index := row * SIDE + column
      gas.scratch[index] =
        (cells[index + 1].flow.y -
          cells[index - 1].flow.y -
          cells[index + SIDE].flow.x +
          cells[index - SIDE].flow.x) /
        (2 * CELL)
    }
  }
  for row in 2 ..< SIDE - 2 {
    for column in 2 ..< SIDE - 2 {
      index := row * SIDE + column
      cell := &cells[index]
      slope := [2]f32 {
        abs(gas.scratch[index + 1]) - abs(gas.scratch[index - 1]),
        abs(gas.scratch[index + SIDE]) - abs(gas.scratch[index - SIDE]),
      }
      if steep := linalg.length(slope); steep > 0.001 {
        push := [2]f32{slope.y, -slope.x} / steep * gas.scratch[index]
        cell.flow += push * (SWIRL * CELL * STEP_SECONDS / 0.1)
      }
      cell.flow += (WIND * DRIFT - cell.flow) * (DRAG * STEP_SECONDS)
    }
  }
}

@(private = "file")
wake_add :: proc(gas: ^Gas, from: [2]f32) {
  way := gas.place - from
  length := linalg.length(way)
  if length < 0.001 {
    return
  }
  cells := &gas.cells[gas.now]
  ahead := way / length
  side := [2]f32{-ahead.y, ahead.x}
  sway := math.sin(math.TAU * f32(gas.step % WAKE_STEPS) / WAKE_STEPS)
  speed := length / STEP_SECONDS
  flow := ahead * speed * PULL + side * min(speed, 1) * WAKE * sway
  for part in 1 ..= FEED_PLACES {
    middle := from + way * f32(part) / FEED_PLACES + side * 0.10 * sway
    local := middle / CELL - [2]f32{f32(gas.first.x), f32(gas.first.y)}
    reach := int(math.ceil(f32(FEED_REACH) / CELL))
    column, row := int(local.x), int(local.y)
    for y in max(row - reach, 1) ..= min(row + reach, SIDE - 2) {
      for x in max(column - reach, 1) ..= min(column + reach, SIDE - 2) {
        away := linalg.length([2]f32{f32(x), f32(y)} + 0.5 - local) * CELL / FEED_REACH
        if away >= 1 {
          continue
        }
        cell := &cells[y * SIDE + x]
        power := (1 - away * away) * (1 - away * away)
        amount := power * FEED * length / FEED_PLACES
        cell.density = min(cell.density + amount, DENSEST)
        cell.heat = min(cell.heat + amount, cell.density)
        cell.flow = linalg.lerp(cell.flow, flow, power * 0.5)
      }
    }
  }
}

@(private = "file")
pressure_solve :: proc(gas: ^Gas) {
  cells := &gas.cells[gas.now]
  for row in 1 ..< SIDE - 1 {
    for column in 1 ..< SIDE - 1 {
      index := row * SIDE + column
      gas.scratch[index] =
        (cells[index + 1].flow.x -
          cells[index - 1].flow.x +
          cells[index + SIDE].flow.y -
          cells[index - SIDE].flow.y) *
        (CELL / 2)
    }
  }
  pressure := &gas.pressure
  for _ in 0 ..< PRESSURE_ROUNDS {
    for row in 1 ..< SIDE - 1 {
      for column in 1 ..< SIDE - 1 {
        index := row * SIDE + column
        around := pressure[index - 1] + pressure[index + 1]
        around += pressure[index - SIDE] + pressure[index + SIDE]
        pressure[index] = (around - gas.scratch[index]) / 4
      }
    }
  }
  for row in 1 ..< SIDE - 1 {
    for column in 1 ..< SIDE - 1 {
      index := row * SIDE + column
      slope := [2]f32 {
        pressure[index + 1] - pressure[index - 1],
        pressure[index + SIDE] - pressure[index - SIDE],
      }
      flow := cells[index].flow - slope / (2 * CELL)
      cells[index].flow = linalg.clamp(flow, -FASTEST, FASTEST)
    }
  }
}

@(private = "file")
gas_move :: proc(gas: ^Gas) {
  old, new := &gas.cells[gas.now], &gas.cells[1 - gas.now]
  corner := gas_corner(gas)
  gas.low, gas.high = max(f32), min(f32)
  for row in 0 ..< SIDE {
    for column in 0 ..< SIDE {
      index := row * SIDE + column
      if row == 0 || column == 0 || row == SIDE - 1 || column == SIDE - 1 {
        new[index] = {}
        continue
      }
      back := old[index].flow * (STEP_SECONDS / CELL)
      cell := cell_between(old, [2]f32{f32(column), f32(row)} - back)
      cell.density = max(cell.density * (1 - FADE * STEP_SECONDS) - FADE_EVEN * STEP_SECONDS, 0)
      cell.heat = min(cell.heat * (1 - (FADE + COOL) * STEP_SECONDS), cell.density)
      new[index] = cell
      if cell.density > FAINTEST {
        place := corner + [2]f32{f32(column), f32(row)} * CELL
        gas.low = linalg.min(gas.low, place)
        gas.high = linalg.max(gas.high, place + CELL)
      }
    }
  }
  gas.now = 1 - gas.now
}

@(private = "file")
cell_between :: proc(cells: ^[shared.GAS_CELLS]Gas_Cell, at: [2]f32) -> Gas_Cell {
  x, y := clamp(at.x, 0, SIDE - 1.001), clamp(at.y, 0, SIDE - 1.001)
  column, row := int(x), int(y)
  part := [2]f32{x - f32(column), y - f32(row)}
  index := row * SIDE + column
  a, b := transmute(#simd[4]f32)cells[index], transmute(#simd[4]f32)cells[index + 1]
  c, d := transmute(#simd[4]f32)cells[index + SIDE], transmute(#simd[4]f32)cells[index + SIDE + 1]
  top := a + (b - a) * (#simd[4]f32)(part.x)
  bottom := c + (d - c) * (#simd[4]f32)(part.x)
  return transmute(Gas_Cell)(top + (bottom - top) * (#simd[4]f32)(part.y))
}

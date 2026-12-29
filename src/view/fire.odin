package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
SHOWN_PER_SECOND :: 15
@(private = "file")
SHOWN_TICKS :: shared.TICKS_PER_SECOND / SHOWN_PER_SECOND
@(private = "file")
STEPS_PER_SHOWN :: 2
@(private = "file")
STEP_SECONDS :: f32(1) / (SHOWN_PER_SECOND * STEPS_PER_SHOWN)
@(private = "file")
WARM_SHOWN :: 2 * SHOWN_PER_SECOND
@(private = "file")
LATE_SHOWN :: SHOWN_PER_SECOND

@(private = "file")
LIFT :: 440
@(private = "file")
SWIRL :: 7
@(private = "file")
AIR_DRAG :: 0.9
@(private = "file")
SIDE_WIND :: -3
@(private = "file")
STORM_WIND :: -18
@(private = "file")
RAIN_LOSS :: 0.3
@(private = "file")
FASTEST :: 130
@(private = "file")
COOLING :: 1.25
@(private = "file")
FLARE_COOLING :: 0.85
@(private = "file")
THIN_COOLING :: 1.0
@(private = "file")
PRESSURE_ROUNDS :: 10
@(private = "file")
PRESSURE_PUSH :: 1.6

@(private = "file")
TONGUES :: 6
@(private = "file")
TONGUE_SHOWN :: 5
@(private = "file")
TONGUE_ROWS :: 4
@(private = "file")
TONGUE_RISE :: 22
@(private = "file")
BED :: 10.5
@(private = "file")
FIRE_SALT :: 4111

@(private = "file")
MAX_SPARKS :: 10
@(private = "file")
SPARK_SECONDS :: 1.1

#assert(shared.TICKS_PER_SECOND % SHOWN_PER_SECOND == 0)

Fire_Cell :: struct {
  flow: [2]f32,
  heat: f32,
}

Spark :: struct {
  at:   [2]f32,
  life: f32,
}

@(private = "file")
Air :: struct {
  strong: bool,
  power:  f32,
  wind:   f32,
}

Fire :: struct {
  ready:    bool,
  shown:    u64,
  now:      int,
  cells:    [2][shared.FIRE_CELLS]Fire_Cell,
  pressure: [shared.FIRE_CELLS]f32,
  work:     [shared.FIRE_CELLS]f32,
  sparks:   [MAX_SPARKS]Spark,
  glow:     f32,
}

@(private)
fire_follow :: proc(fire: ^Fire, rules: ^game.State) {
  shown := rules.tick / SHOWN_TICKS
  strong := game.is_flaring(rules)
  air := Air {
    strong = strong,
    power  = (1.25 if strong else 1) * (1 - RAIN_LOSS * rules.sky.rain),
    wind   = math.lerp(f32(SIDE_WIND), STORM_WIND, rules.sky.wind),
  }
  if !fire.ready || shown < fire.shown || shown - fire.shown > LATE_SHOWN {
    fire^ = {}
    fire.ready = true
    for warm in 0 ..< u64(WARM_SHOWN) {
      fire.shown = shown + warm
      fire_advance(fire, air)
    }
    fire.shown = shown
  }
  for fire.shown < shown {
    fire.shown += 1
    fire_advance(fire, air)
  }
}

@(private)
fire_fill :: proc(fire: ^Fire, target: ^shared.Fire) {
  target.lit = true
  for &cell, index in fire.cells[fire.now] {
    target.cells[index] = {u8(clamp(cell.heat, 0, 1) * 255 + 0.5), 0, 0, 255}
  }
  for spark in fire.sparks {
    if spark.life <= 0 {
      continue
    }
    column, row := int(spark.at.x), int(spark.at.y)
    if column >= 0 && column < shared.FIRE_COLUMNS && row >= 0 && row < shared.FIRE_ROWS {
      life := clamp(spark.life / SPARK_SECONDS, 0, 1)
      target.cells[row * shared.FIRE_COLUMNS + column].g = u8(120 + 135 * life)
    }
  }
}

@(private = "file")
fire_advance :: proc(fire: ^Fire, air: Air) {
  for part in 0 ..< STEPS_PER_SHOWN {
    fire_feed(fire, air.power)
    fire_push(fire, air.wind)
    fire_balance(fire)
    fire_move(fire, FLARE_COOLING if air.strong else COOLING)
    sparks_move(fire, part == 0, air.strong)
  }
  sum: f32
  for cell in fire.cells[fire.now] {
    sum += cell.heat
  }
  fire.glow = math.lerp(fire.glow, sum / shared.FIRE_CELLS, f32(0.6))
}

@(private = "file")
fire_feed :: proc(fire: ^Fire, power: f32) {
  cells := &fire.cells[fire.now]
  for tongue in 0 ..< TONGUES {
    age := int(fire.shown) + tongue * 3
    epoch, part := age / TONGUE_SHOWN, f32(age % TONGUE_SHOWN) / TONGUE_SHOWN
    old := random(epoch, FIRE_SALT + tongue)
    new := random(epoch + 1, FIRE_SALT + tongue)
    strength := (0.55 + 0.7 * math.lerp(old, new, part)) * power
    spot := (f32(tongue) + 0.5) / TONGUES * 2 - 1
    spot += (math.lerp(new, old, part) - 0.5) * 0.35
    middle := shared.FIRE_COLUMNS / 2 + spot * BED
    wide := 2.0 + 1.8 * (1 - abs(spot)) * power
    low := 1 + int(3 * spot * spot)
    for row in low ..< low + TONGUE_ROWS {
      for column in max(int(middle - wide), 1) ..= min(int(middle + wide), shared.FIRE_COLUMNS - 2) {
        away := abs(f32(column) + 0.5 - middle) / wide
        cell := &cells[row * shared.FIRE_COLUMNS + column]
        cell.heat = max(cell.heat, min(strength * (1 - away * away), 1.15))
        cell.flow.y = max(cell.flow.y, TONGUE_RISE * strength)
      }
    }
  }
}

@(private = "file")
fire_push :: proc(fire: ^Fire, wind: f32) {
  cells := &fire.cells[fire.now]
  wide := shared.FIRE_COLUMNS
  for row in 1 ..< shared.FIRE_ROWS - 1 {
    for column in 1 ..< wide - 1 {
      i := row * wide + column
      fire.work[i] =
        (cells[i + 1].flow.y -
          cells[i - 1].flow.y -
          cells[i + wide].flow.x +
          cells[i - wide].flow.x) /
        2
    }
  }
  for row in 1 ..< shared.FIRE_ROWS - 1 {
    for column in 1 ..< wide - 1 {
      i := row * wide + column
      cell := &cells[i]
      slope := [2]f32 {
        abs(fire.work[i + 1]) - abs(fire.work[i - 1]),
        abs(fire.work[i + wide]) - abs(fire.work[i - wide]),
      }
      slope /= linalg.length(slope) + 0.01
      push := [2]f32{slope.y, -slope.x} * fire.work[i] * SWIRL
      push.y += cell.heat * LIFT
      push += ([2]f32{wind, 0} - cell.flow) * AIR_DRAG
      cell.flow = linalg.clamp(cell.flow + push * STEP_SECONDS, -FASTEST, FASTEST)
    }
  }
  fire_edges(cells)
}

@(private = "file")
fire_edges :: proc(cells: ^[shared.FIRE_CELLS]Fire_Cell) {
  wide := shared.FIRE_COLUMNS
  top := (shared.FIRE_ROWS - 1) * wide
  for column in 0 ..< wide {
    cells[column] = {{cells[column + wide].flow.x, 0}, 0}
    cells[top + column] = {cells[top + column - wide].flow, 0}
  }
  for row in 0 ..< shared.FIRE_ROWS {
    left := row * wide
    cells[left] = {cells[left + 1].flow, 0}
    cells[left + wide - 1] = {cells[left + wide - 2].flow, 0}
  }
}

@(private = "file")
fire_balance :: proc(fire: ^Fire) {
  cells := &fire.cells[fire.now]
  wide := shared.FIRE_COLUMNS
  for row in 1 ..< shared.FIRE_ROWS - 1 {
    for column in 1 ..< wide - 1 {
      i := row * wide + column
      fire.work[i] =
        (cells[i + 1].flow.x -
          cells[i - 1].flow.x +
          cells[i + wide].flow.y -
          cells[i - wide].flow.y) /
        2
    }
  }
  p := &fire.pressure
  for _ in 0 ..< PRESSURE_ROUNDS {
    for column in 1 ..< wide - 1 {
      p[column] = p[column + wide]
    }
    for color in 0 ..< 2 {
      for row in 1 ..< shared.FIRE_ROWS - 1 {
        for column := 1 + (row + color) % 2; column < wide - 1; column += 2 {
          i := row * wide + column
          wanted := (p[i - 1] + p[i + 1] + p[i - wide] + p[i + wide] - fire.work[i]) / 4
          p[i] += (wanted - p[i]) * PRESSURE_PUSH
        }
      }
    }
  }
  for row in 1 ..< shared.FIRE_ROWS - 1 {
    for column in 1 ..< wide - 1 {
      i := row * wide + column
      cells[i].flow -= [2]f32{p[i + 1] - p[i - 1], p[i + wide] - p[i - wide]} / 2
    }
  }
  fire_edges(cells)
}

@(private = "file")
fire_move :: proc(fire: ^Fire, cooling: f32) {
  old, new := &fire.cells[fire.now], &fire.cells[1 - fire.now]
  wide := shared.FIRE_COLUMNS
  for row in 0 ..< shared.FIRE_ROWS {
    for column in 0 ..< wide {
      i := row * wide + column
      from := [2]f32{f32(column), f32(row)} + 0.5 - old[i].flow * STEP_SECONDS
      moved := fire_sample(old, from)
      loss := cooling + THIN_COOLING * (1 - min(moved.heat, 1))
      moved.heat = max(moved.heat - loss * STEP_SECONDS, 0)
      new[i] = moved
    }
  }
  fire.now = 1 - fire.now
}

@(private = "file")
fire_sample :: proc(cells: ^[shared.FIRE_CELLS]Fire_Cell, at: [2]f32) -> Fire_Cell {
  wide := shared.FIRE_COLUMNS
  x := clamp(at.x - 0.5, 0, shared.FIRE_COLUMNS - 1)
  y := clamp(at.y - 0.5, 0, shared.FIRE_ROWS - 1)
  column, row := min(int(x), wide - 2), min(int(y), shared.FIRE_ROWS - 2)
  right, top := x - f32(column), y - f32(row)
  index := row * wide + column
  a, b := &cells[index], &cells[index + 1]
  c, d := &cells[index + wide], &cells[index + wide + 1]
  low, high := 1 - top, top
  left := 1 - right
  return {
    flow = (a.flow * left + b.flow * right) * low + (c.flow * left + d.flow * right) * high,
    heat = (a.heat * left + b.heat * right) * low + (c.heat * left + d.heat * right) * high,
  }
}

@(private = "file")
sparks_move :: proc(fire: ^Fire, may_start, strong: bool) {
  often := f32(0.12 if strong else 0.022)
  for &spark, index in fire.sparks {
    if spark.life > 0 {
      flow := fire_sample(&fire.cells[fire.now], spark.at).flow
      shake := random(int(fire.shown), FIRE_SALT + 100 + index) - 0.5
      spark.at += (flow * 0.8 + [2]f32{shake * 26, 12}) * STEP_SECONDS
      spark.life -= STEP_SECONDS
    } else if may_start && random(int(fire.shown), FIRE_SALT + 200 + index) < often {
      across := random(int(fire.shown), FIRE_SALT + 300 + index) * 2 - 1
      spark.at = {shared.FIRE_COLUMNS / 2 + across * BED * 0.7, 8}
      spark.life = SPARK_SECONDS * (0.5 + 0.5 * random(int(fire.shown), FIRE_SALT + 400 + index))
    }
  }
}

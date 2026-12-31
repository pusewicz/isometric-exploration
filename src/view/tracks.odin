package view

import "core:math"

import "../game"
import "../shared"

@(private = "file")
CALM_SECONDS :: 360
@(private = "file")
GUST_WEAR :: 1.7
@(private = "file")
RAIN_SECONDS :: 30
@(private = "file")
FULL_DEPTH :: 0.65
@(private = "file")
ROW_SECONDS :: f32(game.ROWS) / shared.TICKS_PER_SECOND
@(private = "file")
OLDEST_TICKS :: CALM_SECONDS * shared.TICKS_PER_SECOND
@(private = "file")
RIGHT_FOOT :: 1 << 3
@(private = "file")
PAW :: 1 << 4
@(private = "file")
VARIANT_SHIFT :: 5
@(private = "file")
VARIANTS :: 8
@(private = "file")
SALT :: 2203

#assert(shared.TRACK_COLUMNS == game.COLUMNS && shared.TRACK_ROWS == game.ROWS)
#assert(shared.TRACK_MIDDLE == [2]int{game.MIDDLE_COLUMN, game.MIDDLE_ROW})

Print :: struct {
  mark: u8,
  left: f32,
}

Tracks :: struct {
  tick:   u64,
  count:  int,
  prints: [shared.TRACK_HEXES][shared.TRACK_PRINTS]Print,
}

@(private)
tracks_update :: proc(state: ^State, rules: ^game.State) {
  tracks_wear(&state.tracks, rules)
  for index in 0 ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    actor := game.actor_at(rules, id)
    half := stride_half(actor)
    if half < 0 || half == state.strides[index] {
      continue
    }
    hex := game.hex_from_place(game.actor_place(actor))
    if game.hex_is_inside(hex) && !game.level_is_indoor(hex) {
      track_add(&state.tracks, hex, actor.facing, half, id == .Cat)
    }
  }
}

@(private = "file")
track_add :: proc(tracks: ^Tracks, hex: game.Hex, facing: game.Direction, half: int, paw: bool) {
  prints := &tracks.prints[game.hex_index(hex)]
  oldest := 0
  for print, index in prints {
    if print.left < prints[oldest].left {
      oldest = index
    }
  }
  variant := u8(random(tracks.count, SALT) * VARIANTS)
  mark := u8(facing) | variant << VARIANT_SHIFT
  if half > 0 {
    mark |= RIGHT_FOOT
  }
  if paw {
    mark |= PAW
  }
  prints[oldest] = {mark, 1}
  tracks.count += 1
}

@(private = "file")
tracks_wear :: proc(tracks: ^Tracks, rules: ^game.State) {
  passed := rules.tick - tracks.tick if rules.tick > tracks.tick else 0
  if passed > OLDEST_TICKS {
    tracks.prints = {}
    passed = 0
  }
  tracks.tick = rules.tick - passed
  for tracks.tick < rules.tick {
    tracks.tick += 1
    row_wear(tracks, rules, int(tracks.tick % game.ROWS))
  }
}

@(private = "file")
row_wear :: proc(tracks: ^Tracks, rules: ^game.State, row: int) {
  time := f32(tracks.tick % TIME_WRAP) * shared.TICK_SECONDS
  wind := wind_at(time, rules.sky.wind)
  washed := rules.sky.rain / RAIN_SECONDS
  for column in 0 ..< game.COLUMNS {
    hex := game.Hex{i16(column), i16(row)}
    prints := &tracks.prints[game.hex_index(hex)]
    if prints^ == {} {
      continue
    }
    gust := gust_at(&wind, game.hex_place(hex)) * wind.strength
    worn := ((1 + GUST_WEAR * gust) / CALM_SECONDS + washed) * ROW_SECONDS
    for &print in prints {
      print.left -= worn
      if print.left <= 0 {
        print = {}
      }
    }
  }
}

@(private)
tracks_draw :: proc(c: ^Context, tracks: ^Tracks) {
  target := &c.stage.tracks
  power := knob(c, "Look", "Footprints", 1, 0, 2)
  deepest: u8
  for &prints, hex in tracks.prints {
    for print, index in prints {
      depth := u8(math.smoothstep(f32(0), FULL_DEPTH, print.left) * 255 + 0.5)
      target.prints[hex][index] = {print.mark, depth}
      deepest = max(deepest, depth)
    }
  }
  target.power = power if deepest > 0 else 0
}

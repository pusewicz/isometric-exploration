package passes

import "core:math"
import "core:math/linalg"
import sdl "vendor:sdl3"

import "../shared"
import "engine:gpu"

FAR_DEPTH :: 100000.0
@(private)
SHADOW_SIZE :: 4096
@(private)
POTATO_SHADOW_SIZE :: 2048
@(private)
RAIN_MAP_SIZE :: 2048
@(private = "file")
MAP_DEPTH :: 4
@(private = "file")
CAMERA_DISTANCE :: 90
@(private = "file")
CAMERA_FAR :: 200
@(private = "file")
CAMERA_NEAR :: 0.25

@(private)
Light_Data :: struct {
  position_radius: [4]f32,
  color_shadow:    [4]f32,
}

@(private)
Frame_Data :: struct {
  view_projection: matrix[4, 4]f32,
  sun_projection:  matrix[4, 4]f32,
  eye:             [4]f32,
  forward:         [4]f32,
  axis_x:          [4]f32,
  axis_y:          [4]f32,
  size:            [4]f32,
  output:          [4]f32,
  grid:            [4]f32,
  clock:           [4]f32,
  sun:             [4]f32,
  sun_color:       [4]f32,
  ambient_up:      [4]f32,
  ambient_down:    [4]f32,
  outside:         [4]f32,
  occlusion:       [4]f32,
  cut:             [4]f32,
  cut_size:        [4]f32,
  mist:            [4]f32,
  mist_bounds:     [4]f32,
  mist_area:       [4]f32,
  mist_color:      [4]f32,
  tracks:          [4]f32,
  track_middle:    [4]f32,
  clouds:          [4]f32,
  rain_projection: matrix[4, 4]f32,
  rain:            [4]f32,
  rain_area:       [4]f32,
  rain_counts:     [4]u32,
  room:            [4]f32,
  room_size:       [4]f32,
  wet:             [4]f32,
  water:           [4]f32,
  wind:            [4]f32,
  gust_edges:      [4]f32,
  gusts:           [shared.GUST_WAVES]shared.Gust_Wave,
  dust:            [4]f32,
  dust_counts:     [4]u32,
  cloth_boxes:     [shared.CLOTHS][4]f32,
  cloth_points:    [shared.CLOTHS * shared.CLOTH_POINTS][4]f32,
  sweep:           [4]f32,
  sweep_powers:    [4]f32,
  sweep_plan:      [4]i32,
  gas:             [4]f32,
  ghost:           [4]u32,
  counts:          [4]u32,
  look:            [shared.LOOK_VALUES]f32,
  palette:         [shared.MAX_PALETTE]u32,
  lights:          [shared.MAX_LIGHTS]Light_Data,
  materials:       [shared.MAX_MATERIALS][2]u32,
  rays:            [4]f32,
}

#assert(size_of(Frame_Data) <= gpu.UNIFORM_WINDOW)

@(private)
frame_data :: proc(
  data: ^Frame_Data,
  stage: ^shared.Stage,
  grid: shared.Stage_Grid,
  output: [2]int,
  shadow_size: f32,
  moved := [2]f32{},
) {
  data^ = {}
  grid := grid
  forward := [3]f32{0, -shared.PITCH_SINE, -shared.PITCH_COSINE}
  right := [3]f32{1, 0, 0}
  up := [3]f32{0, shared.PITCH_COSINE, -shared.PITCH_SINE}
  shifted := stage.center + moved * grid.unit * {1, 1 / shared.PITCH_SINE}
  center := [3]f32{shifted.x, 0, shifted.y}
  distance, bend, near := f32(CAMERA_DISTANCE), f32(0), f32(1)
  if stage.turned {
    right, up, forward = shared.turn_axes(stage.turn)
    grid.unit = shared.turn_unit(grid, stage.turn)
    center = stage.focus
    if stage.perspective > 0 {
      distance = stage.distance
      bend = stage.perspective / distance
      near = max(distance - 1 / bend, 0) + CAMERA_NEAR
    }
  }
  native := [2]f32{f32(grid.visible.x), f32(grid.visible.y)}
  samples := f32(stage.samples)
  pixels := native * samples
  corner := shared.grid_corner(grid, stage.center) + moved - linalg.floor(native / 2)
  middle := (corner + native / 2) * grid.unit
  eye := right * middle.x - up * middle.y - forward * CAMERA_DISTANCE
  if stage.turned {
    corner = {}
    eye = center - forward * distance
  }
  axis_x := right * grid.unit * native.x / 2
  axis_y := up * grid.unit * native.y / 2
  data.view_projection = view_projection(
    eye,
    forward,
    axis_x,
    axis_y,
    near,
    CAMERA_FAR,
    distance,
    bend,
  )
  data.eye = extend(eye, 0)
  data.forward = extend(forward, CAMERA_FAR)
  data.axis_x = extend(axis_x, bend)
  data.axis_y = extend(axis_y, distance)
  data.size = {pixels.x, pixels.y, 1 / pixels.x, 1 / pixels.y}
  data.output = {f32(output.x), f32(output.y), f32(grid.step), shadow_size}
  data.grid = {corner.x, corner.y, samples, grid.unit}
  data.clock = {stage.time, stage.beat, stage.fade, shared.MIST_DENSEST}
  sun := linalg.normalize(stage.sun)
  data.sun_projection = map_projection(sun, center, stage.shadow_radius, shadow_size)
  data.sun = extend(sun, 0)
  data.sun_color = extend(stage.sun_color, stage.shadow_radius * 2 / shadow_size)
  data.ambient_up = extend(stage.ambient_up, 0)
  data.ambient_down = extend(stage.ambient_down, 0)
  data.outside = extend(stage.outside, stage.haze)
  data.occlusion = {stage.occlusion_radius, stage.occlusion, stage.shadow_radius * MAP_DEPTH, 0}
  if stage.cut.on && .See_Through in stage.features {
    offset := stage.cut.at - eye
    place := [2]f32{linalg.dot(offset, right), -linalg.dot(offset, up)} / grid.unit + native / 2
    data.cut = {place.x, place.y, linalg.dot(offset.xz, forward.xz), 1}
    data.cut_size.xy = stage.cut.radius / grid.unit
  }
  mist := &stage.mist
  data.mist = {mist.amount, mist.height, mist.drift.x, mist.drift.y}
  mist_size := [2]f32{f32(shared.MIST_SIZE.x), f32(shared.MIST_SIZE.y)} * shared.MIST_CELL
  data.mist_bounds.xy = -shared.mist_corner() / mist_size
  data.mist_bounds.zw = 1 / mist_size
  data.mist_area = mist.area
  data.mist_color = {mist.color, 0, mist.turn.x, mist.turn.y}
  data.tracks = {shared.TRACK_COLUMNS, shared.TRACK_ROWS, shared.ROW_DEPTH, stage.tracks.power}
  data.track_middle.xy = {f32(shared.TRACK_MIDDLE.x), f32(shared.TRACK_MIDDLE.y)}
  clouds := &stage.clouds
  data.clouds = {clouds.cover, clouds.light, clouds.drift.x, clouds.drift.y}
  rain_data(data, &stage.rain, center, stage.shadow_radius)
  wind_data(data, stage, center)
  if room := &stage.room; room.open {
    data.room = {room.center.x, room.center.y, room.along.x, room.along.y}
    data.room_size = {room.half.x, room.half.y, room.height, 1}
  }
  for &cloth, index in stage.cloths {
    data.cloth_boxes[index] = {cloth.low.x, cloth.low.y, cloth.size.x, cloth.size.y}
    for offset, point in cloth.offsets {
      data.cloth_points[index * shared.CLOTH_POINTS + point] = extend(offset, 0)
    }
  }
  sweep_data(data, &stage.sweep, center)
  rays := &stage.rays
  data.rays = {rays.softness, 0, 0, 0}
  data.counts = {
    transmute(u32)stage.features,
    u32(len(stage.lights)),
    u32(len(stage.palette)),
    u32(stage.palette_fixed),
  }
  gas := &stage.gas
  data.gas = {gas.corner.x, gas.corner.y, 1.0 / shared.GAS_WIDTH, gas.power}
  data.ghost.x = u32(len(stage.palette) - stage.palette_ghost)
  data.look = stage.look
  data.materials = stage.materials
  for color, index in stage.palette {
    data.palette[index] = u32(color.r) | u32(color.g) << 8 | u32(color.b) << 16
  }
  for light, index in stage.lights {
    data.lights[index] = {
      position_radius = extend(light.position, light.radius),
      color_shadow    = extend(light.color, light.shadow),
    }
  }
}

@(private)
frame_data_follow :: proc(data, now: ^Frame_Data) {
  data.clock = now.clock
  data.rain = now.rain
  data.rain_area = now.rain_area
  data.rain_counts = now.rain_counts
  data.wind = now.wind
  data.gust_edges = now.gust_edges
  data.gusts = now.gusts
  data.dust = now.dust
  data.dust_counts = now.dust_counts
  data.counts.zw = now.counts.zw
  data.palette = now.palette
  data.ghost = now.ghost
}

@(private = "file")
sweep_data :: proc(data: ^Frame_Data, sweep: ^shared.Sweep, center: [3]f32) {
  if sweep.power <= 0 {
    return
  }
  first := linalg.floor(center.xz / PLAN_CELL) - SWEEP_CELLS / 2
  corner := first * PLAN_CELL
  data.sweep = {corner.x, corner.y, PLAN_CELL, sweep.power}
  data.sweep_plan.xy = {i32(int(first.x) + PLAN_MIDDLE.x), i32(int(first.y) + PLAN_MIDDLE.y)}
  data.sweep_powers = {sweep.lamps, sweep.sky, sweep.bounce, PLAN_CELL / sweep.reach}
}

@(private = "file")
RAIN_AREA :: 48
@(private = "file")
RAIN_DROPS :: 13000
@(private = "file")
RAIN_SPLASHES :: 5000
@(private = "file")
RAIN_DRIPS :: 120 * 120

@(private = "file")
rain_data :: proc(data: ^Frame_Data, rain: ^shared.Rain, center: [3]f32, radius: f32) {
  if !rain_is_drawn(rain) {
    return
  }
  source := linalg.normalize([3]f32{-rain.slant.x, 1, -rain.slant.y})
  data.rain_projection = map_projection(source, center, radius, RAIN_MAP_SIZE)
  data.rain = {rain.slant.x, rain.slant.y, radius * 2 / RAIN_MAP_SIZE, radius * MAP_DEPTH}
  data.rain_area = {center.x, center.z, RAIN_AREA, rain.drips}
  data.wet = {rain.wetness, rain.darkness, rain.shine, rain.mirror}
  data.rain_counts = {
    u32(RAIN_DROPS * rain.amount),
    u32(RAIN_SPLASHES * rain.amount),
    RAIN_DRIPS if rain.drips > 0 else 0,
    0,
  }
}

@(private = "file")
DUST_AREA :: 48
@(private = "file")
DUST_GRAINS :: 6000
@(private = "file")
DUST_WISPS :: 260

@(private = "file")
wind_data :: proc(data: ^Frame_Data, stage: ^shared.Stage, center: [3]f32) {
  wind := &stage.wind
  data.wind = {wind.way.x, wind.way.y, wind.strength, wind.travelled}
  data.gust_edges.xy = wind.edges
  data.gusts = wind.waves
  data.dust = {center.x, center.z, DUST_AREA, stage.dust}
  data.dust_counts = {
    u32(DUST_GRAINS * stage.dust),
    u32(DUST_WISPS * stage.dust),
    DUST_GRAINS,
    DUST_WISPS,
  }
}

@(private)
frame_data_mirrored :: proc(source: ^Frame_Data, water: ^shared.Water) -> (data: Frame_Data) {
  height := water.high.y
  reflection := matrix[4, 4]f32{
    1, 0, 0, 0,
    0, -1, 0, 2 * height,
    0, 0, 1, 0,
    0, 0, 0, 1,
  }
  data = source^
  data.view_projection = source.view_projection * reflection
  data.eye.y = 2 * height - source.eye.y
  data.forward.y = -source.forward.y
  data.axis_x.y = -source.axis_x.y
  data.axis_y.y = -source.axis_y.y
  data.outside.rgb = water.sky
  data.cut = {}
  data.water = {height, 1, 0, 0}
  data.counts.x = transmute(u32)(transmute(shared.Features)source.counts.x - {.Occlusion})
  return data
}

@(private)
water_area :: proc(
  frame: ^Frame_Data,
  water: ^shared.Water,
  size: [2]int,
) -> (
  area: sdl.Rect,
  visible: bool,
) {
  return area_of_box(frame, {water.low.x, water.high.y, water.low.z}, water.high, size)
}

@(private)
area_of_box :: proc(
  frame: ^Frame_Data,
  box_low, box_high: [3]f32,
  size: [2]int,
) -> (
  area: sdl.Rect,
  visible: bool,
) {
  low, high := [2]f32{1, 1}, [2]f32{-1, -1}
  for corner in 0 ..< 8 {
    at := [4]f32 {
      box_low.x if corner & 1 == 0 else box_high.x,
      box_low.y if corner & 4 == 0 else box_high.y,
      box_low.z if corner & 2 == 0 else box_high.z,
      1,
    }
    clip := frame.view_projection * at
    if clip.w <= 0 {
      low, high = {-1, -1}, {1, 1}
      break
    }
    low = linalg.min(low, clip.xy / clip.w)
    high = linalg.max(high, clip.xy / clip.w)
  }
  low = linalg.max(low, [2]f32{-1, -1})
  high = linalg.min(high, [2]f32{1, 1})
  if low.x >= high.x || low.y >= high.y {
    return {}, false
  }
  pixels := [2]f32{f32(size.x), f32(size.y)}
  first := linalg.floor([2]f32{low.x + 1, 1 - high.y} / 2 * pixels)
  last := linalg.ceil([2]f32{high.x + 1, 1 - low.y} / 2 * pixels)
  return {i32(first.x), i32(first.y), i32(last.x - first.x), i32(last.y - first.y)}, true
}

@(private)
area_around :: proc(
  frame: ^Frame_Data,
  at: [3]f32,
  reach: [2]f32,
  size: [2]int,
) -> (
  area: sdl.Rect,
  visible: bool,
) {
  clip := frame.view_projection * extend(at, 1)
  if clip.w <= 0 {
    return {}, false
  }
  pixels := [2]f32{f32(size.x), f32(size.y)}
  middle := ([2]f32{clip.x, -clip.y} / clip.w + 1) / 2 * pixels
  wide := reach / (clip.w * frame.grid.w) * frame.grid.z
  first := linalg.floor(linalg.clamp(middle - wide, [2]f32{}, pixels))
  last := linalg.ceil(linalg.clamp(middle + wide, [2]f32{}, pixels))
  if first.x >= last.x || first.y >= last.y {
    return {}, false
  }
  return {i32(first.x), i32(first.y), i32(last.x - first.x), i32(last.y - first.y)}, true
}

@(private = "file")
SWAY_ROOM :: 1.0

@(private)
box_is_near_cut :: proc(frame: ^Frame_Data, rows: ^[3][4]f32, low, high: [3]f32) -> bool {
  middle := (low + high) / 2
  half := (high - low) / 2
  center, reach: [3]f32
  for row, axis in rows {
    center[axis] = linalg.dot(row.xyz, middle) + row.w
    reach[axis] = linalg.dot(linalg.abs(row.xyz), half) + SWAY_ROOM
  }
  offset := center - frame.eye.xyz
  forward := [3]f32{frame.forward.x, 0, frame.forward.z}
  nearest := linalg.dot(offset, forward) - linalg.dot(reach, linalg.abs(forward))
  if nearest > frame.cut.z {
    return false
  }
  across := [2][3]f32{frame.axis_x.xyz, frame.axis_y.xyz}
  size := frame.size.xy / frame.grid.z
  for axis, index in across {
    unit := axis * size[index] / 2 / linalg.dot(axis, axis)
    side := f32(1) if index == 0 else -1
    place := linalg.dot(offset, unit) * side + size[index] / 2
    if abs(place - frame.cut[index]) >
       frame.cut_size[index] + linalg.dot(reach, linalg.abs(unit)) {
      return false
    }
  }
  return true
}

@(private)
rain_is_drawn :: proc(rain: ^shared.Rain) -> bool {
  return rain.amount > 0 || rain.wetness > 0
}

@(private)
frame_data_from :: proc(source: ^Frame_Data, projection: matrix[4, 4]f32) -> (data: Frame_Data) {
  data = source^
  data.view_projection = projection
  data.eye.w = 1
  return data
}

@(private = "file")
extend :: proc(value: [3]f32, last: f32) -> [4]f32 {
  return {value.x, value.y, value.z, last}
}

@(private = "file")
view_projection :: proc(
  eye, forward, axis_x, axis_y: [3]f32,
  near, far: f32,
  distance: f32 = 0,
  bend: f32 = 0,
) -> matrix[4, 4]f32 {
  x := axis_x / linalg.dot(axis_x, axis_x)
  y := axis_y / linalg.dot(axis_y, axis_y)
  z := forward * ((1 + (far - distance) * bend) / (far - near))
  w := forward * bend
  depth := -linalg.dot(z, eye) - near * (1 + (far - distance) * bend) / (far - near)
  return {
    x.x,
    x.y,
    x.z,
    -linalg.dot(x, eye),
    y.x,
    y.y,
    y.z,
    -linalg.dot(y, eye),
    z.x,
    z.y,
    z.z,
    depth,
    w.x,
    w.y,
    w.z,
    1 - distance * bend - linalg.dot(w, eye),
  }
}

@(private = "file")
map_projection :: proc(toward, center: [3]f32, radius, size: f32) -> matrix[4, 4]f32 {
  forward := -toward
  right := linalg.normalize(linalg.cross(forward, [3]f32{0, 1, 0}))
  up := linalg.cross(right, forward)
  texel := radius * 2 / size
  x := math.floor(linalg.dot(center, right) / texel) * texel
  y := math.floor(linalg.dot(center, up) / texel) * texel
  middle := right * x + up * y + forward * linalg.dot(center, forward)
  eye := middle - forward * radius * 2
  return view_projection(eye, forward, right * radius, up * radius, 0, radius * MAP_DEPTH)
}

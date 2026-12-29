package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
FAR_AWAY :: 90
@(private = "file")
FLIGHT_FOCUS :: 8
@(private = "file")
FLIGHT_HEIGHT :: 3.7

@(private = "file")
Flight_Point :: struct {
  eye:    [3]f32,
  target: [3]f32,
}

@(private = "file", rodata)
FLIGHT := [?]Flight_Point {
  {{-2, 5.5, 16}, {1.6, 1, 3.2}},
  {{2.6, 3.2, 10}, {1.6, 1.2, 2.5}},
  {{-2.5, 2.6, 5.2}, {-6, 1.4, 0}},
  {{-8, 3.8, 4.4}, {-13, 1.2, 1.5}},
  {{-14, 4.5, -2}, {-10, 1.5, -10}},
  {{-16.5, 5.6, -13}, {-6, 1.5, -15}},
  {{-7, 7.6, -19}, {2, 2, -9}},
  {{1.5, 5, -13}, {7.5, 2.2, -8.6}},
  {{2.6, 5.2, -5}, {3, 1.2, 4}},
  {{5, 4, 0.5}, {11, 1.4, 4}},
  {{15.5, 6, 7.5}, {6, 1, 7}},
  {{9, 6.5, 16.5}, {1, 1, 6}},
}

@(private = "file", rodata)
HAZE := [shared.Mood][3]f32 {
  .Day     = {0.64, 0.66, 0.69},
  .Dusk    = {0.50, 0.33, 0.34},
  .Night   = {0.11, 0.13, 0.21},
  .Morning = {0.70, 0.67, 0.66},
}

flight_draw :: proc(c: ^Context, rules: ^game.State, fraction: f32) {
  stage := c.stage
  blend := math.lerp(rules.flight_previous, rules.flight, fraction)
  if blend <= 0 {
    return
  }
  blend = math.smoothstep(f32(0), 1, blend)
  eye, target := flight_at(
    math.lerp(f32(rules.flight_ticks), f32(rules.flight_ticks + 1), fraction),
  )
  forward := linalg.normalize(target - eye)
  yaw := math.atan2(-forward.x, -forward.z)
  tilt := math.asin(-forward.y) - math.asin(f32(shared.PITCH_SINE))
  zoom := math.log2(f32(shared.VIEW_LINES) / shared.PIXELS_PER_UNIT / 2 / FLIGHT_HEIGHT)
  way := yaw - stage.turn.yaw
  way -= math.round(way / math.TAU) * math.TAU
  center := [3]f32{stage.center.x, 0, stage.center.y}
  stage.turned = true
  stage.turn = {
    yaw  = stage.turn.yaw + way * blend,
    tilt = math.lerp(stage.turn.tilt, tilt, blend),
    zoom = math.lerp(stage.turn.zoom, zoom, blend),
  }
  stage.focus = linalg.lerp(center, eye + forward * FLIGHT_FOCUS, blend)
  stage.distance = math.pow(FAR_AWAY, 1 - blend) * math.pow(FLIGHT_FOCUS, blend)
  stage.perspective = blend
  stage.outside = clouds_haze(c, HAZE[c.mood])
  stage.haze = blend
}

@(private)
flight_at :: proc(ticks: f32) -> (eye, target: [3]f32) {
  place := ticks / game.FLIGHT_POINT_TICKS
  first := int(math.floor(place))
  part := place - f32(first)
  points: [4]Flight_Point
  for &point, index in points {
    point = FLIGHT[(first + index + len(FLIGHT) - 1) % len(FLIGHT)]
  }
  eye = curve(points[0].eye, points[1].eye, points[2].eye, points[3].eye, part)
  target = curve(points[0].target, points[1].target, points[2].target, points[3].target, part)
  return eye, target
}

@(private = "file")
curve :: proc(a, b, c, d: [3]f32, t: f32) -> [3]f32 {
  return(
    0.5 *
    (2 * b +
        (c - a) * t +
        (2 * a - 5 * b + 4 * c - d) * t * t +
        (3 * b - a - 3 * c + d) * t * t * t) \
  )
}

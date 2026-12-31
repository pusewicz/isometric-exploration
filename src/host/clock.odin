package main

import "core:time"

import "../shared"

MAX_FRAME_SECONDS :: 0.1
SLEEP_GAP :: 3 * time.Second

Clock :: struct {
  left:    f64,
  pressed: shared.Actions,
  order:   shared.Order,
  zoom:    f32,
  drag:    [2]f32,
  wall:    time.Time,
}

clock_advance :: proc(clock: ^Clock, seconds: f64, pressed: shared.Actions) -> (ticks: int) {
  clock.pressed += pressed
  clock.left += min(seconds, MAX_FRAME_SECONDS)
  ticks = int(clock.left * shared.TICKS_PER_SECOND + 1e-6)
  clock.left = max(clock.left - f64(ticks) * shared.TICK_SECONDS, 0)
  return ticks
}

clock_take :: proc(clock: ^Clock) -> (pressed: shared.Actions, order: shared.Order) {
  pressed, order = clock.pressed, clock.order
  clock.pressed = {}
  clock.order = shared.NO_ORDER
  return pressed, order
}

clock_tick_fraction :: proc(clock: ^Clock) -> f32 {
  return f32(clock.left * shared.TICKS_PER_SECOND)
}

clock_slept :: proc(clock: ^Clock, now: time.Time) -> bool {
  previous := clock.wall
  clock.wall = now
  return previous != {} && time.diff(previous, now) > SLEEP_GAP
}

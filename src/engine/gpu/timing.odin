package gpu

import sdl "vendor:sdl3"
import "webgpu:wgpu"

MAX_TIMINGS :: 24
MAX_RAY_TIMINGS :: 8
TIMING_SETS :: 4

Timing :: struct {
  name:         string,
  milliseconds: f64,
}

@(private)
Timing_Set :: struct {
  queries:  wgpu.QuerySet,
  resolved: wgpu.Buffer,
  mapped:   wgpu.Buffer,
  names:    [dynamic; MAX_TIMINGS]string,
  busy:     bool,
}

@(private)
Timer :: struct {
  supported: bool,
  on:        bool,
  fresh:     bool,
  sets:      [TIMING_SETS]Timing_Set,
  last_end:  u64,
  results:   [dynamic; MAX_TIMINGS + MAX_RAY_TIMINGS]Timing,
}

TimePass :: proc(handle: ^sdl.GPUCommandBuffer, name: string) {
  (^Commands)(handle).timing_name = name
}

timings_supported :: proc() -> bool {
  return graphics.timer.supported
}

timings_enable :: proc(on: bool) {
  graphics.timer.on = on && graphics.timer.supported
}

timings_take :: proc() -> []Timing {
  if !graphics.timer.fresh {
    return nil
  }
  graphics.timer.fresh = false
  return graphics.timer.results[:]
}

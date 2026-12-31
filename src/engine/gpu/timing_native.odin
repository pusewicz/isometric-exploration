#+build !js
package gpu

import "webgpu:wgpu"

@(private = "file")
TIMING_BYTES :: MAX_TIMINGS * 2 * size_of(u64)

@(private)
timer_create :: proc(timer: ^Timer) {
  timer.supported = bool(wgpu.AdapterHasFeature(graphics.adapter, .TimestampQuery))
  if !timer.supported {
    return
  }
  for &set in timer.sets {
    set.queries = wgpu.DeviceCreateQuerySet(
      graphics.device,
      &{type = .Timestamp, count = MAX_TIMINGS * 2},
    )
    set.resolved = wgpu.DeviceCreateBuffer(
      graphics.device,
      &{usage = {.QueryResolve, .CopySrc}, size = TIMING_BYTES},
    )
    set.mapped = wgpu.DeviceCreateBuffer(
      graphics.device,
      &{usage = {.CopyDst, .MapRead}, size = TIMING_BYTES},
    )
  }
}

@(private)
timer_destroy :: proc(timer: ^Timer) {
  if !timer.supported {
    return
  }
  for &set in timer.sets {
    wgpu.QuerySetRelease(set.queries)
    wgpu.BufferRelease(set.resolved)
    wgpu.BufferRelease(set.mapped)
  }
  timer^ = {}
}

@(private)
timing_begin :: proc(
  commands: ^Commands,
  writes: ^wgpu.PassTimestampWrites,
) -> ^wgpu.PassTimestampWrites {
  timer := &graphics.timer
  name := commands.timing_name
  commands.timing_name = ""
  if !timer.on || name == "" || commands.timing_skipped {
    return nil
  }
  set := timing_set(commands)
  if set == nil || len(set.names) == MAX_TIMINGS {
    return nil
  }
  first := u32(len(set.names) * 2)
  append(&set.names, name)
  writes^ = {
    querySet                  = set.queries,
    beginningOfPassWriteIndex = first,
    endOfPassWriteIndex       = first + 1,
  }
  return writes
}

@(private)
timing_set :: proc(commands: ^Commands) -> ^Timing_Set {
  if commands.timing != nil || commands.timing_skipped {
    return commands.timing
  }
  for &set in graphics.timer.sets {
    if !set.busy {
      set.busy = true
      clear(&set.names)
      commands.timing = &set
      return &set
    }
  }
  commands.timing_skipped = true
  return nil
}

@(private)
timing_add :: proc(timer: ^Timer, name: string, start, end: u64, scale: f64) {
  first := max(start, timer.last_end)
  append(&timer.results, Timing{name, f64(end - min(first, end)) * scale})
  timer.last_end = max(timer.last_end, end)
}

@(private)
timing_resolve :: proc(commands: ^Commands) {
  set := commands.timing
  if set == nil {
    return
  }
  count := u32(len(set.names) * 2)
  size := u64(count) * size_of(u64)
  wgpu.CommandEncoderResolveQuerySet(commands.encoder, set.queries, 0, count, set.resolved, 0)
  wgpu.CommandEncoderCopyBufferToBuffer(commands.encoder, set.resolved, 0, set.mapped, 0, size)
}

@(private)
timing_read :: proc(set: ^Timing_Set) {
  if set != nil {
    size := uint(len(set.names) * 2 * size_of(u64))
    wgpu.BufferMapAsync(set.mapped, {.Read}, 0, size, {callback = on_timings, userdata1 = set})
  }
  if graphics.timer.on {
    wgpu.DevicePoll(graphics.device, false)
  }
}

@(private = "file")
on_timings :: proc "c" (status: wgpu.MapAsyncStatus, message: string, user_data, _: rawptr) {
  context = graphics.ctx
  set := (^Timing_Set)(user_data)
  defer {
    rays_timings_end(set)
    set.busy = false
  }
  if status != .Success {
    return
  }
  timer := &graphics.timer
  ticks := wgpu.BufferGetConstMappedRangeSlice(set.mapped, 0, uint(len(set.names) * 2), u64)
  scale := f64(wgpu.QueueGetTimestampPeriod(graphics.queue)) / 1e6
  clear(&timer.results)
  for name, index in set.names {
    rays_timings(timer, set, index, scale)
    timing_add(timer, name, ticks[index * 2], ticks[index * 2 + 1], scale)
  }
  rays_timings(timer, set, len(set.names), scale)
  timer.fresh = true
  wgpu.BufferUnmap(set.mapped)
}

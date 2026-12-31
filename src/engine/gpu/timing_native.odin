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
  if commands.timing == nil {
    for &set in timer.sets {
      if !set.busy {
        set.busy = true
        clear(&set.names)
        commands.timing = &set
        break
      }
    }
    if commands.timing == nil {
      commands.timing_skipped = true
      return nil
    }
  }
  set := commands.timing
  if len(set.names) == MAX_TIMINGS {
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
  defer set.busy = false
  if status != .Success {
    return
  }
  timer := &graphics.timer
  ticks := wgpu.BufferGetConstMappedRangeSlice(set.mapped, 0, uint(len(set.names) * 2), u64)
  scale := f64(wgpu.QueueGetTimestampPeriod(graphics.queue)) / 1e6
  clear(&timer.results)
  for name, index in set.names {
    start, end := max(ticks[index * 2], timer.last_end), ticks[index * 2 + 1]
    append(&timer.results, Timing{name, f64(end - min(start, end)) * scale})
    timer.last_end = max(timer.last_end, end)
  }
  rays_timings(timer)
  timer.fresh = true
  wgpu.BufferUnmap(set.mapped)
}

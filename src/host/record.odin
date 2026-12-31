#+build !js
package main

import "core:fmt"
import "core:log"
import "core:os"
import "core:slice"
import "core:time"

import "../passes"
import "../shared"
import "engine:audio"
import "engine:gpu"
import "engine:physics"
import "engine:platform"
import "engine:recorder"
import "engine:renderer"

RECORD_RATE :: 60

@(private = "file")
MEASURE_ROUNDS :: 24
@(private = "file")
MEASURE_DRAWS :: 12

record :: proc(app: ^App) -> bool {
  options := &app.options
  size := [2]int {
    options.width if options.width > 0 else 1280,
    options.height if options.height > 0 else 720,
  }
  if !os.is_directory(options.record) {
    if error := os.make_directory_all(options.record); error != nil {
      log.errorf("Cannot create %s: %v", options.record, error)
      return false
    }
  }
  defer module_destroy(&app.module)
  defer physics.physics_destroy(&app.physics)
  module_init(&app.module, options.seed) or_return
  defer audio.audio_destroy(&app.audio)
  defer destroy_renderer(app)
  renderer.renderer_init(&app.renderer, nil) or_return
  passes.passes_init(&app.passes, &app.renderer) or_return
  app.passes.stage.keep = options.keep
  audio.audio_init(&app.audio) or_return
  if options.data != "" {
    user_data_open(&app.user_data, options.data) or_return
  }
  app.settings = user_data_load_settings(&app.user_data)
  user_data_close(&app.user_data)
  app_apply_settings(app, &app.window)
  load_assets(app) or_return
  whole := replay_is_loaded(&app.replay) && options.from == 0 && options.seconds == 0
  if replay_is_loaded(&app.replay) {
    replay_begin(&app.replay, &app.module) or_return
  }

  layout := shared.picture_layout(size)
  first := int(options.from * RECORD_RATE + 0.5)
  samples: [dynamic][2]f32
  defer delete(samples)
  saved: bool
  if options.seconds > 0 {
    for _ in 0 ..< first {
      record_step(app, layout, nil) or_return
    }
    saved = record_video(app, size, int(options.seconds * RECORD_RATE + 0.5))
  } else {
    for step := 0; whole || step <= first; step += 1 {
      if app.replay.end != .None {
        break
      }
      record_step(app, layout, &samples) or_return
    }
    if options.run > 0 {
      return record_run(app, size, layout)
    }
    saved = record_picture(app, size) && record_sound(app, samples[:])
    if options.measure {
      saved &= record_measure(app, size)
    }
  }
  status := app.module.api.game_status(app.module.game)
  log.infof(
    "Seed %d, tick %d, bot finished: %v, hash %x",
    status.seed,
    status.tick,
    status.bot_finished,
    status.hash,
  )
  if replay_is_loaded(&app.replay) && !replay_report(&app.replay) {
    return false
  }
  if faults := renderer.renderer_faults(); faults > 0 {
    log.errorf("The graphics card reported %d faults", faults)
    return false
  }
  return saved
}

@(private = "file")
record_step :: proc(app: ^App, layout: shared.Picture_Layout, samples: ^[dynamic][2]f32) -> bool {
  if reloaded, _ := module_poll(&app.module); reloaded {
    load_assets(app) or_return
  }
  app_update(
    app,
    {interrupted = options_open_menu(app)},
    platform.window_prompts(&app.window),
    1.0 / RECORD_RATE,
    layout,
  )
  block: [audio.SAMPLE_RATE / RECORD_RATE][2]f32
  audio.audio_render(&app.audio, block[:])
  if samples != nil {
    append(samples, ..block[:])
  }
  return true
}

@(private = "file")
capture :: proc(
  app: ^App,
  size: [2]int,
  allocator := context.allocator,
) -> (
  image: renderer.Image,
  ok: bool,
) {
  target := renderer.capture_create(&app.renderer, size) or_return
  defer renderer.capture_destroy(&app.renderer, &target)
  renderer.capture_begin(&app.renderer, &target)
  drawn := passes.passes_draw(
    &app.passes,
    &app.renderer,
    &target,
    &app.frame.picture,
    app.tweak.sprites[:],
  )
  image = renderer.capture_end(&app.renderer, &target, allocator) or_return
  return image, drawn
}

@(private = "file")
measure_draws :: proc(app: ^App, target: ^renderer.Target) -> bool {
  for _ in 0 ..< MEASURE_DRAWS {
    renderer.capture_begin(&app.renderer, target)
    passes.passes_draw(
      &app.passes,
      &app.renderer,
      target,
      &app.frame.picture,
      app.tweak.sprites[:],
    ) or_return
    renderer.capture_discard(target) or_return
  }
  renderer.renderer_wait()
  return true
}

@(private = "file")
record_measure :: proc(app: ^App, size: [2]int) -> bool {
  target := renderer.capture_create(&app.renderer, size) or_return
  defer renderer.capture_destroy(&app.renderer, &target)
  times: [MEASURE_ROUNDS]f64
  gpu.timings_enable(false)
  for &spent in times {
    start := time.tick_now()
    measure_draws(app, &target) or_return
    spent = time.duration_milliseconds(time.tick_since(start)) / MEASURE_DRAWS
  }
  slice.sort(times[:])
  log.infof("Frame time: median %.3f ms, fastest %.3f ms", times[MEASURE_ROUNDS / 2], times[0])
  table := new(Timing_Table)
  defer free(table)
  table.open = true
  timing_take_graphics(table)
  clear(&table.rows)
  for _ in 0 ..< MEASURE_ROUNDS {
    measure_draws(app, &target) or_return
    timing_take_graphics(table)
  }
  gpu.timings_enable(false)
  timing_log(table)
  return true
}

@(private = "file")
record_picture :: proc(app: ^App, size: [2]int) -> bool {
  image := capture(app, size) or_return
  defer delete(image.pixels)
  return renderer.image_save(image, record_path(app, "picture.png"))
}

@(private = "file")
record_video :: proc(app: ^App, size: [2]int, count: int) -> bool {
  layout := shared.picture_layout(size)
  samples: [dynamic][2]f32
  defer delete(samples)
  video, started := recorder.video_start(record_path(app, "picture.mp4"), size, RECORD_RATE)
  stepped := true
  drawn := started
  for _ in 0 ..< count {
    if app.replay.end != .None {
      break
    }
    if !record_step(app, layout, &samples) {
      stepped = false
      break
    }
    if drawn {
      drawn = record_frame(app, &video, size)
    }
  }
  finished := started && recorder.video_finish(&video)
  heard := stepped && record_sound(app, samples[:])
  if heard && !(drawn && finished) {
    log.error("There is no complete video. The sound file is complete")
  }
  return heard && drawn && finished
}

@(private = "file")
record_frame :: proc(app: ^App, video: ^recorder.Video, size: [2]int) -> bool {
  defer free_all(context.temp_allocator)
  image := capture(app, size, context.temp_allocator) or_return
  return recorder.video_write(video, image.pixels)
}

@(private = "file")
record_path :: proc(app: ^App, name: string) -> string {
  path, error := os.join_path({app.options.record, name}, context.temp_allocator)
  assert(error == nil)
  return path
}

@(private = "file")
record_sound :: proc(app: ^App, samples: [][2]f32) -> bool {
  return recorder.wave_save(record_path(app, "sound.wav"), samples, audio.SAMPLE_RATE)
}

@(private = "file")
record_run :: proc(app: ^App, size: [2]int, layout: shared.Picture_Layout) -> bool {
  target := renderer.capture_create(&app.renderer, size) or_return
  defer renderer.capture_destroy(&app.renderer, &target)
  count := app.options.run
  steps: f32
  moving :: proc(app: ^App, steps: ^f32) {
    app.frame.picture.stage.center += {app.options.pan * steps^ / RECORD_RATE, 0}
    steps^ += 1
  }
  one :: proc(app: ^App, target: ^renderer.Target) -> bool {
    renderer.capture_begin(&app.renderer, target)
    passes.passes_draw(
      &app.passes,
      &app.renderer,
      target,
      &app.frame.picture,
      app.tweak.sprites[:],
    ) or_return
    return renderer.capture_discard(target)
  }
  if app.options.shots {
    for index in 0 ..< count {
      record_step(app, layout, nil) or_return
      moving(app, &steps)
      image := capture(app, size) or_return
      name := fmt.tprintf("frame_%03d.png", index)
      renderer.image_save(image, record_path(app, name)) or_return
      delete(image.pixels)
    }
    return true
  }
  gpu.timings_enable(true)
  totals := make([dynamic]f64)
  defer delete(totals)
  names: [dynamic]string
  sums: [dynamic]f64
  defer delete(names)
  defer delete(sums)
  for index in 0 ..< count {
    record_step(app, layout, nil) or_return
    moving(app, &steps)
    gpu.timings_enable(true)
    one(app, &target) or_return
    renderer.renderer_wait()
    passes_of := gpu.timings_take()
    if index < 12 || len(passes_of) == 0 {
      continue
    }
    total: f64
    for pass in passes_of {
      total += pass.milliseconds
      found := false
      for name, at in names {
        if name == pass.name {
          sums[at] += pass.milliseconds
          found = true
        }
      }
      if !found {
        append(&names, pass.name)
        append(&sums, pass.milliseconds)
      }
    }
    append(&totals, total)
  }
  gpu.timings_enable(false)
  start := time.tick_now()
  for _ in 0 ..< count {
    record_step(app, layout, nil) or_return
    moving(app, &steps)
    one(app, &target) or_return
  }
  renderer.renderer_wait()
  wall := time.duration_milliseconds(time.tick_since(start)) / f64(count)
  mean: f64
  for total in totals {
    mean += total / f64(len(totals))
  }
  sorted := slice.clone(totals[:], context.temp_allocator)
  slice.sort(sorted)
  last := len(sorted) - 1
  log.infof(
    "Run keep %d pan %.1f: %d frames, mean %.3f, median %.3f, 95%% %.3f, 99%% %.3f, highest %.3f, wall with processor %.3f",
    app.options.keep,
    app.options.pan,
    len(sorted),
    mean,
    sorted[len(sorted) / 2],
    sorted[last * 95 / 100],
    sorted[last * 99 / 100],
    sorted[last],
    wall,
  )
  for name, at in names {
    log.infof("  mean for each frame, %s: %.3f", name, sums[at] / f64(len(totals)))
  }
  for total, index in totals {
    if index < 24 || total > 3.5 && app.options.keep == 2 {
      log.infof("  frame %d: %.3f", index, total)
    }
  }
  return true
}

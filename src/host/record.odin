#+build !js
package main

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
  passes.passes_init(&app.passes, &app.renderer, app.options.rays == .on) or_return
  audio.audio_init(&app.audio) or_return
  if options.data != "" {
    user_data_open(&app.user_data, options.data) or_return
  }
  app.settings = user_data_load_settings(&app.user_data)
  user_data_close(&app.user_data)
  app.settings.potato |= options.potato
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
    if options.measure {
      return measure_moving(app, size, layout)
    }
    saved = record_video(app, size, int(options.seconds * RECORD_RATE + 0.5))
  } else {
    for step := 0; whole || step <= first; step += 1 {
      if app.replay.end != .None {
        break
      }
      record_step(app, layout, &samples) or_return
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
    defer free_all(context.temp_allocator)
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
measure_moving :: proc(app: ^App, size: [2]int, layout: shared.Picture_Layout) -> bool {
  target := renderer.capture_create(&app.renderer, size) or_return
  defer renderer.capture_destroy(&app.renderer, &target)
  table := new(Timing_Table)
  defer free(table)
  table.open = true
  timing_take_graphics(table)
  clear(&table.rows)
  totals: [dynamic]f64
  defer delete(totals)
  for step in 0 ..< int(app.options.seconds * RECORD_RATE + 0.5) {
    defer free_all(context.temp_allocator)
    record_step(app, layout, nil) or_return
    picture := &app.frame.picture
    picture.stage.center.x += app.options.moving * f32(step) / RECORD_RATE
    gpu.timings_enable(true)
    renderer.capture_begin(&app.renderer, &target)
    passes.passes_draw(&app.passes, &app.renderer, &target, picture) or_return
    renderer.capture_discard(&target) or_return
    renderer.renderer_wait()
    total: f64
    for pass in gpu.timings_take() {
      timing_add(table, .Graphics, pass.name, pass.milliseconds)
      total += pass.milliseconds
    }
    if step >= MEASURE_DRAWS {
      append(&totals, total)
    }
  }
  gpu.timings_enable(false)
  slice.sort(totals[:])
  log.infof(
    "Different frames: mean %.3f ms, median %.3f ms, slowest %.3f ms",
    slice.reduce(totals[:], f64(0), proc(sum, spent: f64) -> f64 {return sum + spent}) /
    f64(len(totals)),
    totals[len(totals) / 2],
    totals[len(totals) - 1],
  )
  timing_log(table)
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

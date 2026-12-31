package speed

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:time"

import "../../src/game"
import "../../src/module"
import "../../src/shared"
import "engine:physics"

SAMPLES :: 5000
TICKS_PER_SAMPLE :: 10
MORNING_HOUR :: 7
MORNING_HOURS :: game.DAY_HOURS + MORNING_HOUR - game.START_HOUR

main :: proc() {
  api := module.module_api()
  game, game_error := mem.alloc(api.game.size, api.game.align)
  view, view_error := mem.alloc(api.view.size, api.view.align)
  assert(game_error == nil && view_error == nil)
  frame := new(shared.Frame)
  world := new(physics.World)
  defer physics.physics_destroy(world)
  settings := shared.settings_default()
  rules_times := make([]time.Duration, SAMPLES)
  frame_times := make([]time.Duration, SAMPLES)
  seed := u64(1)
  api.game_init(game, seed)
  api.view_init(view, game)
  for sample in 0 ..< SAMPLES {
    if api.game_status(game).bot_finished {
      seed += 1
      api.game_init(game, seed)
    }
    start := time.tick_now()
    for _ in 0 ..< TICKS_PER_SAMPLE {
      api.game_step(game, api.game_bot(game))
    }
    middle := time.tick_now()
    rules_times[sample] = time.tick_diff(start, middle) / TICKS_PER_SAMPLE
    frame_time(&api, view, game, world, &settings, frame)
    api.game_step(game, api.game_bot(game))
    frame_times[sample] = frame_time(&api, view, game, world, &settings, frame)
  }
  report("rules", rules_times)
  report("frame", frame_times)
  api.game_init(game, seed)
  for _ in 0 ..< MORNING_HOURS {
    api.game_step(game, {pressed = {.Time}})
  }
  for &spent in frame_times {
    for _ in 0 ..< TICKS_PER_SAMPLE {
      api.game_step(game, {})
    }
    frame_time(&api, view, game, world, &settings, frame)
    api.game_step(game, {})
    spent = frame_time(&api, view, game, world, &settings, frame)
  }
  report("morning", frame_times)
}

@(private = "file")
frame_time :: proc(
  api: ^shared.Api,
  view, game: rawptr,
  world: ^physics.World,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) -> time.Duration {
  start := time.tick_now()
  shared.frame_clear(frame, shared.picture_layout(shared.CANVAS_SMALLEST))
  input := shared.View_Input {
    seconds = shared.TICK_SECONDS,
    scenes  = &api.assets.picture.scenes,
    physics = physics.physics_of(world),
  }
  api.view_update(view, game, input, settings, frame)
  return time.tick_since(start)
}

@(private = "file")
report :: proc(name: string, times: []time.Duration) {
  slice.sort(times)
  middle := time.duration_microseconds(times[len(times) / 2])
  slow := time.duration_microseconds(times[len(times) * 99 / 100])
  fmt.printfln("%s %.3f %.3f", name, middle, slow)
}

package main

import "core:math/linalg"
import "core:time"

import "../shared"
import "engine:audio"
import "engine:physics"
import "engine:platform"

DRAG_TURN :: 0.35
DRAG_TURN_LIMIT :: 6.0
CLICK_ROOM :: 5.0
EDGE_WIDTH :: 4

Drag :: struct {
  down:    bool,
  fixed:   bool,
  way:     f32,
  place:   [2]f32,
  clicked: bool,
}

is_on_console :: proc(app: ^App, pointer: platform.Pointer) -> bool {
  world := app.frame.layout.world
  return world != {} && pointer.position.x >= f32(world.x)
}

@(private = "file")
drag_units :: proc(app: ^App, pixels: [2]f32) -> [2]f32 {
  grid := shared.stage_grid(app.frame.layout.world, app.frame.stage.resolution)
  return pixels / f32(grid.step) * grid.unit
}

@(private = "file")
drag_turn :: proc(motion: [2]f32) -> [2]f32 {
  return linalg.clamp(motion * -DRAG_TURN, -DRAG_TURN_LIMIT, DRAG_TURN_LIMIT)
}

drag_update :: proc(app: ^App, input: ^platform.Window_Input) {
  drag := &app.drag
  hovered := app.tweak.hovered
  on_console := is_on_console(app, input.pointer)
  pointer := &input.pointer
  drag.clicked = false
  if pointer.turning && !hovered && !on_console {
    input.turn = drag_turn(pointer.motion)
  }
  if pointer.pressed && !hovered {
    drag.down = true
    drag.fixed = on_console
    drag.way = 0
    drag.place = pointer.position
  } else if drag.down {
    drag.way += linalg.length(pointer.motion)
  }
  if !drag.down {
    return
  }
  if drag.way > CLICK_ROOM && pointer.down && !drag.fixed {
    if app.frame.turning {
      input.turn = drag_turn(pointer.motion)
    } else {
      input.drag = drag_units(app, drag.place - pointer.position)
    }
  }
  drag.place = pointer.position
  if pointer.released {
    drag.clicked = drag.way <= CLICK_ROOM
    drag.down = false
    drag.way = 0
  }
}

edge_pan :: proc(
  input: ^platform.Window_Input,
  hovered: bool,
  layout: shared.Picture_Layout,
) -> [2]f32 {
  pointer := &input.pointer
  size := [2]f32{f32(layout.pixels.x), f32(layout.pixels.y)}
  place := pointer.position
  if !pointer.inside || pointer.down || pointer.turning || hovered || input.touch {
    return {}
  }
  if min(place.x, place.y) < 0 || place.x > size.x || place.y > size.y {
    return {}
  }
  edge := f32(EDGE_WIDTH * layout.scale)
  pan: [2]f32
  for &side, axis in pan {
    side = f32(int(place[axis] >= size[axis] - edge)) - f32(int(place[axis] < edge))
  }
  return linalg.normalize0(pan)
}

@(private = "file")
view_pointer :: proc(
  app: ^App,
  pointer: platform.Pointer,
  layout: shared.Picture_Layout,
) -> shared.View_Pointer {
  size := [2]f32{f32(layout.pixels.x), f32(layout.pixels.y)}
  place := pointer.position
  seen := min(place.x, place.y) > 0 && place.x < size.x && place.y < size.y
  inside := seen && !app.tweak.hovered && app.drag.way <= CLICK_ROOM
  return {
    position = place,
    inside = inside,
    down = inside && app.drag.down,
    clicked = inside && app.drag.clicked,
    runs = pointer.shift,
  }
}

app_update :: proc(
  app: ^App,
  input: platform.Window_Input,
  prompts: [shared.Action]shared.Prompt,
  seconds: f64,
  layout: shared.Picture_Layout,
) {
  input := input
  input.pan = edge_pan(&input, app.tweak.hovered, layout)
  m := &app.module
  playing := online_is_playing(app)
  if !app.frame.paused && (playing || !input.interrupted) {
    if !app.tweak.hovered && !is_on_console(app, input.pointer) {
      app.clock.zoom += input.pointer.wheel
    }
    start := time.tick_now()
    pressed := input.pressed if !app.frame.blocked else {}
    rules_input := input.input if !app.frame.blocked else {}
    ticks := clock_advance(&app.clock, seconds * f64(1 - app.frame.slowness), pressed)
    app.clock.drag += rules_input.drag
    for _ in 0 ..< ticks {
      step_game(app, rules_input) or_break
    }
    timing_add_since(&app.tweak.timing, "Rules", start)
  }
  view_input := shared.View_Input {
    seconds       = f32(min(seconds, MAX_FRAME_SECONDS)),
    tick_fraction = clock_tick_fraction(&app.clock),
    pressed       = input.pressed,
    device        = input.device,
    prompts       = prompts,
    captured      = input.captured != nil,
    interrupted   = input.interrupted && !playing,
    online        = app.online.status,
    starting      = app.starting,
    asking        = app.online.asking,
    typed         = input.typed,
    erased        = input.erased,
    pasted        = input.pasted,
    touch         = input.touch,
    screen_fixed  = input.screen_fixed,
    scenes        = &m.api.assets.picture.scenes,
    tweaks        = &app.tweak.tweaks,
    overlays      = tweak_overlays(&app.tweak),
    physics       = physics.physics_of(&app.physics),
    pointer       = view_pointer(app, input.pointer, layout),
    pan           = input.pan,
    drag          = app.clock.drag,
  }
  shared.frame_clear(&app.frame, layout)
  start := time.tick_now()
  m.api.view_update(m.view, m.game, view_input, &app.settings, &app.frame)
  app.starting = false
  timing_add_since(&app.tweak.timing, "View", start)
  timing_add(&app.tweak.timing, .Processor, FRAME_ROW, seconds * 1000)
  timing_take_graphics(&app.tweak.timing)
  fps_add(&app.tweak.fps, seconds)
  if app.frame.order != shared.NO_ORDER {
    app.clock.order = app.frame.order
  }
  app.clock.pressed += app.frame.pressed
  tweak_toggle(&app.tweak, app.frame.overlays)
  tweak_update(&app.tweak, &app.frame, input.pointer, layout.pixels, input.touch_density)
  audio.audio_set_paused(&app.audio, {.Effects, .Music} if app.frame.paused else {})
  audio.audio_update(&app.audio, app.frame.sounds[:], app.frame.loops[:])
}

app_apply_settings :: proc(app: ^App, window: ^platform.Window) {
  volumes: [shared.Volume]f32
  for steps, volume in app.settings.volumes {
    level := f32(steps) / shared.VOLUME_STEPS
    volumes[volume] = level * level
  }
  audio.audio_set_volume(
    &app.audio,
    0 if app.options.mute else volumes[.Master],
    {.Effects = volumes[.Effects], .Music = volumes[.Music], .Interface = volumes[.Interface]},
  )
  platform.window_set_bindings(window, &app.settings)
}

package view

import "core:fmt"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
TIME_WRAP :: 3600 * shared.TICKS_PER_SECOND
@(private = "file")
STEP_UNITS :: game.WALK_UNITS / 2

State :: struct {
  menu:    Menu,
  changes: int,
  orders:  int,
  uses:    [game.Spot_Kind]int,
  strides: [game.Actor_Id]int,
  mist:    Mist,
  fire:    Fire,
}

state_init :: proc(state: ^State, rules: ^game.State) {
  state^ = {}
  remember(state, rules)
}

state_update :: proc(
  state: ^State,
  rules: ^game.State,
  input: shared.View_Input,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  input := input
  sounds_update(state, rules, frame)
  remember(state, rules)
  frame.background = {0, 0, 0, 1}
  build_stage(state, rules, &input, frame)
  menu_update(&state.menu, input, settings, frame)
  if state.menu.page == .Closed {
    panel_draw(rules, &input, settings.language, frame)
  } else {
    frame.order = shared.NO_ORDER
  }
  menu_draw(&state.menu, &input, settings, frame)
}

@(private = "file")
remember :: proc(state: ^State, rules: ^game.State) {
  state.changes = rules.changes
  state.orders = rules.orders
  state.uses = rules.uses
  for &actor, id in rules.actors {
    state.strides[id] = stride_half(&actor)
  }
}

@(private)
stride_half :: proc(actor: ^game.Actor) -> int {
  if actor.activity != .Walk {
    return -1
  }
  return actor.stride / STEP_UNITS
}

@(private = "file")
build_stage :: proc(
  state: ^State,
  rules: ^game.State,
  input: ^shared.View_Input,
  frame: ^shared.Frame,
) {
  stage := &frame.stage
  stage.waiting = len(input.scenes[stage.scene].models) == 0
  if stage.waiting {
    return
  }
  pack, opened := shared.pack_open(input.scenes[stage.scene].models)
  fmt.assertf(opened, "The pack of %v is damaged", stage.scene)
  tick := int(rules.tick % TIME_WRAP)
  c := Context {
    stage  = stage,
    frame  = frame,
    tweaks = input.tweaks,
    pack   = pack,
    time   = f32(tick) * shared.TICK_SECONDS,
    tick   = tick,
    mood   = rules.mood,
  }
  rate := shared.RATES[rules.rate]
  stage.time = c.time
  stage.beat = f32(tick * rate / shared.TICKS_PER_SECOND) / f32(rate)
  lamps := look_prepare(&c, rules)
  if rules.exhibit != .None {
    exhibit_draw(&c, rules.exhibit)
    return
  }
  stage.center = linalg.lerp(rules.camera.previous, rules.camera.value, input.tick_fraction)
  if turn := game.turn_between(rules, input.tick_fraction); turn != {} {
    stage.turned = true
    stage.turn = turn
  }
  stage.focus = {stage.center.x, 0, stage.center.y}
  flight_draw(&c, rules, input.tick_fraction)
  fire_follow(&state.fire, rules)
  scene_draw(&c, rules, &state.fire, lamps)
  mist_draw(&c, &state.mist, rules)
  if stage.perspective == 0 && input.pointer.inside && state.menu.page == .Closed {
    grid := shared.stage_grid(frame.layout.pixels, stage.resolution)
    pixel := linalg.floor(input.pointer.position / f32(grid.step)) + 0.5
    ground := shared.grid_to_ground(grid, stage.center, pixel)
    if stage.turned {
      ground = shared.turn_to_ground(grid, stage.turn, stage.center, pixel)
    }
    hover := game.hex_from_place(ground)
    cursor_draw(&c, rules, hover)
    if input.pointer.clicked {
      frame.order = game.order_of(hover)
    }
  }
}

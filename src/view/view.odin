package view

import "core:fmt"

import "../game"
import "../shared"

@(private = "file")
TIME_WRAP :: 3600 * shared.TICKS_PER_SECOND
@(private = "file")
STEP_UNITS :: game.WALK_UNITS / 2

State :: struct {
  menu:     Menu,
  changes:  int,
  orders:   int,
  uses:     [game.Spot_Kind]int,
  strides:  [game.Actor_Id]int,
  shots:    int,
  reloads:  int,
  thunders: int,
  fallen:   bit_set[game.Actor_Id;u8],
  mist:     Mist,
  fire:     Fire,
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
  eye := eye_take(rules, input.tick_fraction, frame.layout)
  canvas := shared.picture_canvas(frame)
  areas := interface_areas(rules, &input, settings.language, canvas)
  hover: Maybe(game.Hex)
  if state.menu.page == .Closed {
    hover = eye_hover(&eye, rules, &input.pointer, areas[:])
  }
  build_stage(state, rules, &input, &eye, hover, frame)
  menu_update(&state.menu, input, settings, frame)
  if state.menu.page == .Closed {
    panel_draw(rules, &input, settings.language, frame)
    fight_draw(rules, &eye, hover, &areas, &input, settings.language, frame)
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
  state.shots = rules.fight.shots
  state.reloads = rules.fight.reloads
  state.fallen = fallen(rules)
  state.thunders = thunders(rules)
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
  eye: ^Eye,
  hover: Maybe(game.Hex),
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
  stage.center = eye.center
  stage.turned = eye.turn != {}
  stage.turn = eye.turn
  stage.focus = {stage.center.x, 0, stage.center.y}
  flight_draw(&c, rules, input.tick_fraction)
  fire_follow(&state.fire, rules)
  scene_draw(&c, rules, &state.fire, lamps)
  mist_draw(&c, &state.mist, rules)
  if hex, ok := hover.?; ok {
    cursor_draw(&c, rules, hex)
    if input.pointer.clicked {
      frame.order = game.order_of(hex)
    }
  }
}

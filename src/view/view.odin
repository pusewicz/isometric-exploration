package view

import "core:fmt"

import "../game"
import "../shared"

@(private)
TIME_WRAP :: 3600 * shared.TICKS_PER_SECOND
@(private = "file")
STEP_UNITS :: game.WALK_UNITS / 2

World :: struct {
  role:  game.Role,
  shown: bool,
}

State :: struct {
  menu:      Menu,
  changes:   int,
  orders:    int,
  uses:      [game.Spot_Kind]int,
  pets:      int,
  laughs:    u64,
  cues:      int,
  asleep:    bool,
  strides:   [game.ACTORS]int,
  shots:     int,
  reloads:   int,
  thunders:  int,
  wins:      int,
  losses:    int,
  phase:     game.Fight_Phase,
  online:    shared.Online_Status,
  guests:    Guests,
  facts:     game.Facts,
  turns:     int,
  events:    Events,
  fallen:    bit_set[game.Actor_Id;u16],
  world:     World,
  mist:      Mist,
  gas:       Gas,
  talk:      Talk,
  hears:     int,
  saying:    Saying,
  footsteps: Footsteps,
  tracks:    Tracks,
  sway:      Sway,
  blood:     Blood,
  score:     Score,
  feel:      Feel,
  seen:      u64,
}

state_init :: proc(state: ^State, rules: ^game.State) {
  state^ = {}
  remember(state, rules)
  score_init(&state.score, rules)
  event_add(&state.events, .Camp_Is_Quiet)
}

state_update :: proc(
  state: ^State,
  rules: ^game.State,
  input: shared.View_Input,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  input := input
  if state.world != world_of(rules) {
    state.tracks = {}
    state.blood = {}
    state.feel = {}
    remember(state, rules)
  }
  sounds_update(state, rules, frame)
  events_update(state, rules, input.online)
  speech_update(state, rules, frame)
  talk_update(state, rules)
  footsteps_update(state, rules)
  tracks_update(state, rules)
  blood_update(state, rules, &input.physics)
  feel_update(state, rules, &input, settings.shake, frame)
  remember(state, rules)
  state.online = input.online
  frame.background = {0, 0, 0, 1}
  if !rules.pinned || rules.panel || state.menu.page != .Closed {
    frame.layout = shared.layout_with_console(frame.layout)
  }
  language := settings.language
  was_open := state.menu.page != .Closed
  console := console_take(frame, rules, &input, was_open)
  if button, ok := console_press(&console, rules, was_open); ok {
    pressed := button_action(rules, button)
    input.pressed += pressed & {.Menu, .Say}
    frame.pressed = pressed - {.Menu, .Say}
    if button == .Full_Screen {
      settings.full_screen = !settings.full_screen
      shared.frame_sound(frame, int(Sound.Click), group = .Interface, gain = 0.3)
    }
  }
  saying_update(state, rules, &input, frame)
  menu_update(&state.menu, &input, &console, settings, frame)
  menu_open := state.menu.page != .Closed
  frame.blocked = menu_open || input.asking || state.saying.open
  frame.turning = rules.turning && !rules.panel
  frame.typing |= state.saying.open
  frame.enter_says = input.online.state == .Playing && !menu_open
  defer arrow_draw(rules, &input, frame)
  console_arrange(&console, rules, menu_open)
  console.potato = settings.potato
  console.health = state.feel.health[game.PLAYER]
  eye := eye_take(
    rules,
    input.tick_fraction,
    frame.layout,
    input.drag,
    settings.potato,
    feel_shift(&state.feel),
    settings.shake,
  )
  cinema := &state.feel.cinema
  cinema_eye(cinema, rules, input.tick_fraction, &eye)
  hover: Maybe(game.Hex)
  offer: Maybe(game.Offer)
  if !menu_open && !cinema.on {
    hover = eye_hover(&eye, rules, &input.pointer)
  }
  if hex, ok := hover.?; ok && game.fight_may_act(rules, game.PLAYER) {
    offer = game.fight_offer(rules, hex)
  }
  if hex, ok := hover.?; ok && input.pointer.clicked {
    place := input.pointer.position / eye.scale
    if chosen, offered := offer.?; offered && feel_refuse(&state.feel, chosen.refusal, place) {
      shared.frame_sound(frame, int(Sound.Empty), group = .Interface, gain = 0.5)
    } else if rules.fight.phase == .Quiet && game.order_is_possible(rules, hex) {
      feel_ring(&state.feel, hex)
    }
  }
  frame.stage.potato = settings.potato
  build_stage(state, rules, &input, &eye, hover, frame)
  if !cinema.on {
    cursor_draw(rules, &eye, hover, &input, frame)
  }
  ring_draw(&state.feel, &eye, frame)
  if !menu_open {
    areas: Areas
    feel_draw(&state.feel, rules, &areas, language, frame)
    saying_draw(&state.saying, &areas, language, frame)
    dialog_speak(rules, &eye, &areas, language, frame)
    reason_draw(&state.feel, rules, &areas, language, frame)
    fight_draw(&state.feel, rules, &eye, offer, &areas, &input, language, frame)
    balloons_draw(rules, &eye, &areas, frame)
    names_draw(rules, &eye, &areas, frame)
    if !rules.dialog.open && !cinema.on {
      talk_draw(&state.talk, rules, &eye, &areas, language, frame)
      ghost_speak(rules, &eye, &areas, language, frame)
      meeting_speak(rules, &eye, &areas, language, frame)
    }
    stranger_name(rules, &eye, hover, &areas, language, frame)
  }
  if console.box.size.x <= 0 {
    return
  }
  if menu_open {
    draw_box(frame, {}, {console.box.position.x, console.box.size.y}, {0, 0, 0, 0.5})
  }
  console_draw(&console, rules, &input, offer, menu_open, language, frame)
  if menu_open {
    menu_draw(&state.menu, &input, &console, settings, frame)
  } else {
    glass_draw(&console, rules, &input, offer, &state.events, language, frame)
    if row, ok := panel_row(&console, rules); ok && console.clicked && !was_open {
      frame.order = game.order_of_row(row)
    }
    if row, ok := reply_row(&console, rules, language); ok && console.clicked && !was_open {
      frame.order = game.order_of_reply(row)
    }
  }
}

@(private = "file")
world_of :: proc(rules: ^game.State) -> World {
  return {rules.online.role, rules.online.shown}
}

@(private = "file")
remember :: proc(state: ^State, rules: ^game.State) {
  state.world = world_of(rules)
  state.guests = guests_of(rules)
  state.seen = rules.tick
  state.changes = rules.changes
  state.orders = rules.orders
  state.uses = rules.uses
  state.pets = rules.cat.pets
  state.facts = rules.save.facts
  state.turns = rules.dialog.turns
  state.laughs = ghost_laughs(rules.tick)
  state.cues = bunker_cues(rules)
  state.hears = rules.online.hears
  state.asleep = rules.actors[.Cat].activity == .Sleep
  state.shots = rules.fight.shots
  state.reloads = rules.fight.reloads
  state.wins = rules.fight.wins
  state.losses = rules.fight.losses
  state.phase = rules.fight.phase
  state.fallen = fallen(rules)
  state.thunders = thunders(rules)
  for index in 0 ..< game.actor_count(rules) {
    state.strides[index] = stride_half(game.actor_at(rules, game.Actor_Id(index)))
  }
}

@(private)
stride_half :: proc(actor: ^game.Actor) -> int {
  if actor.activity not_in game.MOVING {
    return -1
  }
  return int(actor.stride) / STEP_UNITS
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
  scene := &input.scenes[stage.scene]
  parts_select(stage, rules, scene)
  stage.waiting = len(scene.models) == 0 || stage.needed - scene.loaded != {}
  if stage.waiting {
    return
  }
  pack, opened := shared.pack_open(scene.models)
  fmt.assertf(opened, "The pack of %v is damaged", stage.scene)
  tick := int(rules.tick % TIME_WRAP)
  c := Context {
    stage  = stage,
    frame  = frame,
    tweaks = input.tweaks,
    pack   = pack,
    time   = f32(tick) * shared.TICK_SECONDS,
    part   = input.tick_fraction,
    tick   = tick,
    day    = daylight_at(rules),
  }
  rate := shared.RATES[rules.rate]
  stage.time = c.time
  stage.beat = f32(tick * rate / shared.TICKS_PER_SECOND) / f32(rate)
  time_control(&c, rules)
  lamps := look_prepare(&c, rules, &state.blood)
  materials_prepare(&c, input.scenes[stage.scene].materials)
  if rules.exhibit != .None {
    exhibit_draw(&c, rules.exhibit, rules.actors[game.PLAYER].character)
    return
  }
  stage.center = eye.center
  stage.turned = eye.turn != {}
  stage.turn = eye.turn
  stage.focus = {stage.center.x, 0, stage.center.y}
  flight_draw(&c, rules, input.tick_fraction)
  dust_prepare(&c, rules)
  sway := sway_prepare(&c, &state.sway, &state.feel, rules, &input.physics)
  scene_draw(&c, rules, lamps, &sway, &state.feel.cinema)
  effects_draw(&c, &state.feel, rules)
  footsteps_draw(&c, &state.footsteps, rules)
  tracks_draw(&c, &state.tracks)
  blood_draw(&c, &state.blood, rules)
  mist_draw(&c, &state.mist, rules)
  gas_draw(&c, &state.gas, rules)
  if hex, ok := hover.?; ok && input.pointer.clicked {
    frame.order = game.order_of(hex, input.pointer.runs)
  }
}

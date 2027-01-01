package game

import "core:math"
import "core:math/linalg"

import "../protocol"
import "../shared"

SCROLL_SPEED :: 0.98 * shared.VIEW_UNITS
FOLLOW_ROOM :: [2]f32{4.5, 5}
FOLLOW_SPEED :: 3.2
CAMERA_LIMIT :: [2]f32{34, 32}
CAMERA_LOW :: [2]f32{-16, -60}
VIEW_REACH :: [2]f32{shared.VIEW_UNITS * 8.0 / 9, shared.VIEW_UNITS / (2 * shared.PITCH_SINE)}
FLARE_TICKS :: 5 * shared.TICKS_PER_SECOND
PINNED_SEEDS :: 1_000_000
PINNED_DAYS :: YEAR_DAYS + 1
CAMERA_PLACES :: 12
TURN_POSES :: 19
TURN_SHOW :: 18
TURN_DIRECTIONS :: 8
TURN_SPEED :: 0.02
TURN_SECONDS :: 20
TILT_LOW :: -0.20
TILT_HIGH :: 0.94
ZOOM_LIMIT :: [2]f32{-0.6, 2}
ZOOM_STEP :: 0.12
RETURN_SPEED :: 0.09
RETURN_END :: 0.004
FLIGHT_BLEND_TICKS :: 3 * shared.TICKS_PER_SECOND
FLIGHT_POINT_TICKS :: 3 * shared.TICKS_PER_SECOND

Row :: enum u8 {
  Weather,
  Palette,
  Dither,
  Rate,
  Resolution,
  Shadows,
  Occlusion,
  See_Through,
  Turn,
  Raider,
}

Exhibit :: enum u8 {
  None,
  Drifter_Walk,
  Tinker_Walk,
  Keeper_Walk,
  Drifter_Use,
  Tinker_Use,
  Keeper_Use,
  Drifter_Fidget,
  Tinker_Fidget,
  Keeper_Fidget,
  Drifter_Stalk,
  Drifter_Shoot,
  Drifter_Reload,
  Drifter_Hurt,
  Drifter_Fall,
  Raider_Fidget,
  Raider_Stalk,
  Raider_Shoot,
  Raider_Reload,
  Raider_Hurt,
  Raider_Fall,
}

Outfit :: enum u8 {
  None,
  Scavenger,
  Guard,
  Traveller,
  Lookout,
  Worker,
}

Camera :: struct {
  target:   [2]f32,
  value:    [2]f32,
  previous: [2]f32,
  follows:  bool,
}

State :: struct {
  seed:            u64,
  tick:            u64,
  random:          Random,
  pinned:          bool,
  exhibit:         Exhibit,
  outfit:          Outfit,
  day_start:       int,
  date_start:      int,
  palette:         shared.Palette_Choice,
  rate:            shared.Rate_Choice,
  resolution:      shared.Resolution,
  features:        shared.Features,
  panel:           bool,
  row:             Row,
  changes:         int,
  camera:          Camera,
  turning:         bool,
  showing:         bool,
  flying:          bool,
  flight:          f32,
  flight_previous: f32,
  flight_ticks:    int,
  spinning:        bool,
  turn:            shared.Turn,
  turn_previous:   shared.Turn,
  actors:          [Actor_Id]Actor,
  guests:          [protocol.MAX_PLAYERS]Actor,
  names:           [protocol.MAX_PLAYERS]protocol.Name,
  guest_slots:     int,
  ways:            [ACTORS]Way,
  open:            Board,
  ordered:         Maybe(Hex),
  orders:          int,
  fidget_at:       u64,
  flare_until:     u64,
  alarm_until:     u64,
  lamp_on:         bool,
  uses:            [Spot_Kind]int,
  cat:             Cat,
  strangers:       Strangers,
  dialog:          Dialog,
  station:         Station,
  idle_ticks:      int,
  fight:           Fight,
  sky:             Sky,
  save:            Save,
  save_revision:   int,
  online:          Online,
}

state_init :: proc(state: ^State, seed: u64) {
  state^ = {}
  state.seed = seed
  state.open = board_open()
  state.random.state = seed
  state.features = shared.ALL_FEATURES
  state.resolution = .Fine
  state.lamp_on = true
  state.day_start = START_HOUR * HOUR_TICKS
  for &actor, id in state.actors {
    actor.hex = LEVEL_STARTS[id].hex
    actor.facing = LEVEL_STARTS[id].facing
    actor.wait = (4 + 5 * int(id)) * shared.TICKS_PER_SECOND
  }
  for &guest in state.guests {
    guest.activity = .Away
  }
  start := limit_camera(hex_place(state.actors[PLAYER].hex))
  state.camera = {start, start, start, true}
  state.fidget_at = 3 * shared.TICKS_PER_SECOND
  if seed >= PINNED_SEEDS {
    pin(state, seed - PINNED_SEEDS)
  }
  fight_init(state)
  weather_init(state)
  cat_init(state)
  strangers_init(state)
}

state_step :: proc(state: ^State, input: shared.Input) {
  state.tick += 1
  input := input
  dialog_take(state, &input)
  if .Primary in input.pressed {
    state.panel = !state.panel
    state.changes += 1
  }
  if .Time in input.pressed && state.online.role == .Alone {
    time_skip(state)
    state.changes += 1
  }
  if state.panel {
    step := int(.Down in input.pressed) - int(.Up in input.pressed)
    state.row = wrap(state.row, step)
    if side := int(.Right in input.pressed) - int(.Left in input.pressed); side != 0 {
      change(state, state.row, side)
    }
  }
  if hex, ok := order_hex(input.order); ok {
    order(state, hex, order_runs(input.order))
  } else if row, chosen := order_row(input.order); chosen && state.panel {
    state.row = row
    change(state, row, 1)
  }
  fight_press(state, input.pressed)
  if .Turn in input.pressed {
    change(state, .Turn, 1)
  }
  if input.turn != {} && !state.turning {
    change(state, .Turn, 1)
  }
  if state.online.role != .Client {
    weather_step(state)
  }
  if state.online.role == .Alone {
    if minute, chosen := order_time(input.order); chosen {
      time_choose(state, minute)
    } else if day, turned := order_day(input.order); turned {
      day_choose(state, day)
    } else {
      time_step(state)
    }
  }
  step_turn(state, input)
  step_camera(state, input)
  if state.online.role == .Client {
    online_step(state)
  } else {
    people_step(state)
  }
  dialog_step(state)
  if player_is_idle(state) {
    state.idle_ticks += 1
  } else {
    state.idle_ticks = 0
  }
}

is_people_step :: proc(state: ^State) -> bool {
  return state.tick % u64(shared.TICKS_PER_SECOND / shared.RATES[state.rate]) == 0
}

@(private = "file")
people_step :: proc(state: ^State) {
  if is_people_step(state) {
    people_walk(state, UNITS_PER_SECOND / shared.RATES[state.rate])
  }
  if state.fight.phase == .Quiet {
    for id in Actor_Id {
      errand_step(state, id)
    }
    fidget_step(state)
    cat_step(state)
    strangers_step(state)
  } else {
    strangers_hush(state)
  }
  fight_step(state)
  cart_follow(state, state.actors[.Peddler].hex)
}

player_is_idle :: proc(state: ^State) -> bool {
  activity := state.actors[PLAYER].activity
  return activity == .Stand || activity == .Fidget
}

order_target :: proc(state: ^State, hex: Hex) -> (wanted: Hex, spot: Maybe(Spot_Kind), ok: bool) {
  if !hex_is_inside(hex) {
    return {}, nil, false
  }
  if level_is_open(hex) {
    return hex, nil, true
  }
  kind := level_spot(hex) or_return
  return LEVEL_SPOTS[kind].hex, kind, true
}

order_is_possible :: proc(state: ^State, hex: Hex) -> bool {
  path: Path
  if friend, found := stranger_at(state, hex); found {
    _, reached := actor_way(state, PLAYER, state.actors[friend].hex, nil, &path)
    return reached
  }
  if cat_is_at(state, hex) {
    _, reached := actor_way(state, PLAYER, state.actors[.Cat].hex, nil, &path)
    return reached
  }
  wanted, spot := order_target(state, hex) or_return
  _, ok := actor_way(state, PLAYER, wanted, spot, &path)
  if !ok && spot != nil {
    _, ok = actor_way(state, PLAYER, wanted, nil, &path)
  }
  return ok
}

@(private = "file")
order :: proc(state: ^State, hex: Hex, runs: bool) {
  if state.online.role == .Client {
    if order_is_possible(state, hex) {
      state.online.wanted = protocol.Walk{u32(hex_index(hex)), runs}
      state.actors[PLAYER].talks = stranger_wanted(state, hex)
      order_accept(state, hex)
    }
    return
  }
  if state.fight.phase != .Quiet {
    fight_order(state, hex, runs)
    return
  }
  switch order_send(state, PLAYER, hex, runs) {
  case .Refused:
  case .Near:
    state.changes += 1
  case .Sent:
    order_accept(state, hex)
  }
}

@(private)
Order_Result :: enum u8 {
  Refused,
  Near,
  Sent,
}

@(private)
order_send :: proc(state: ^State, id: Actor_Id, hex: Hex, runs: bool) -> Order_Result {
  if friend, found := stranger_at(state, hex); found {
    sent := actor_send(state, id, state.actors[friend].hex, nil, runs = runs, talks = friend)
    return .Sent if sent else .Refused
  }
  if cat_is_at(state, hex) {
    sent := actor_send(state, id, state.actors[.Cat].hex, nil, pets = true, runs = runs)
    return .Sent if sent else .Refused
  }
  wanted, spot, ok := order_target(state, hex)
  if !ok {
    return .Refused
  }
  if actor_send(state, id, wanted, spot, runs = runs) {
    return .Sent
  }
  if spot != nil && actor_send(state, id, wanted, nil, runs = runs) {
    ask_to_leave(state, wanted, id)
    return .Near
  }
  return .Refused
}

@(private = "file")
order_accept :: proc(state: ^State, hex: Hex) {
  state.ordered = hex
  state.orders += 1
  state.idle_ticks = 0
  state.camera.follows = true
}

roof_is_open :: proc(state: ^State) -> bool {
  return level_is_indoor(state.actors[PLAYER].hex)
}

is_flaring :: proc(state: ^State) -> bool {
  return state.tick < state.flare_until
}

@(private)
spot_use :: proc(state: ^State, spot: Spot_Kind) {
  state.uses[spot] += 1
  switch spot {
  case .Brazier:
    state.flare_until = state.tick + FLARE_TICKS
  case .Lamp:
    state.lamp_on = !state.lamp_on
  case .Radio:
    state.station = Station((int(state.station) + 1) % len(Station))
  case .Door:
    alarm_start(state)
  case .Pump, .Bench, .Bell:
  }
}

@(private = "file")
step_camera :: proc(state: ^State, input: shared.Input) {
  camera := &state.camera
  camera.previous = camera.value
  move := [2]f32{} if state.panel || state.turning || state.dialog.open else input.move
  if input.pan != {} && !state.turning {
    move = linalg.clamp(move + input.pan, -1, 1)
  }
  if .Center in input.pressed && !state.turning {
    camera.follows = true
    camera.target = limit_camera(actor_place(&state.actors[PLAYER]))
  }
  drag := camera_drag(state, input.drag)
  if move != {} || drag != {} {
    camera.follows = false
    camera.target += move * {1, 1 / shared.PITCH_SINE} * SCROLL_SPEED * shared.TICK_SECONDS
  } else if camera.follows {
    offset := actor_place(&state.actors[PLAYER]) - camera.target
    outside := linalg.max(linalg.abs(offset) - FOLLOW_ROOM, 0) * linalg.sign(offset)
    camera.target += outside * FOLLOW_SPEED * shared.TICK_SECONDS
  }
  camera.target = limit_camera(camera.target)
  dragged := limit_camera(camera.target + drag)
  camera.previous += dragged - camera.target
  camera.target = dragged
  camera.value = camera.target
}

@(private = "file")
camera_drag :: proc(state: ^State, drag: [2]f32) -> [2]f32 {
  if state.panel || state.turning {
    return {}
  }
  return drag * {1, 1 / shared.PITCH_SINE}
}

camera_between :: proc(state: ^State, fraction: f32, drag: [2]f32) -> [2]f32 {
  camera := &state.camera
  place := linalg.lerp(camera.previous, camera.value, fraction)
  return limit_camera(place + camera_drag(state, drag))
}

camera_can_pan :: proc(state: ^State, pan: [2]f32) -> bool {
  return limit_camera(state.camera.target + pan) != state.camera.target
}

@(private)
camera_show :: proc(state: ^State, place: [2]f32) {
  center := limit_camera(place)
  state.camera = {center, center, center, true}
}

@(private = "file")
step_turn :: proc(state: ^State, input: shared.Input) {
  turn := &state.turn
  state.turn_previous = turn^
  step_flight(state)
  if !state.turning {
    turn.yaw *= 1 - RETURN_SPEED
    turn.tilt *= 1 - RETURN_SPEED
    turn.zoom *= 1 - RETURN_SPEED
    if max(abs(turn.yaw), abs(turn.tilt), abs(turn.zoom)) < RETURN_END {
      turn^ = {}
    }
    return
  }
  if .Center in input.pressed {
    state.flying = state.spinning
    state.spinning = !state.spinning && state.flight == 0
  }
  move := input.turn if state.panel else input.turn + input.move
  if move != {} {
    state.spinning = false
    state.flying = false
    turn.yaw += move.x * TURN_SPEED
    turn.tilt = clamp(turn.tilt - move.y * TURN_SPEED, TILT_LOW, TILT_HIGH)
  }
  if state.spinning {
    turn.yaw += math.TAU * shared.TICK_SECONDS / TURN_SECONDS
  }
  turn.zoom = clamp(turn.zoom + input.zoom * ZOOM_STEP, ZOOM_LIMIT[0], ZOOM_LIMIT[1])
  if abs(turn.yaw) > math.PI {
    whole := math.sign(turn.yaw) * math.TAU
    turn.yaw -= whole
    state.turn_previous.yaw -= whole
  }
}

@(private = "file")
step_flight :: proc(state: ^State) {
  state.flight_previous = state.flight
  if state.flying && state.flight == 0 {
    state.flight_ticks = 0
  }
  step := f32(1) / FLIGHT_BLEND_TICKS
  state.flight = clamp(state.flight + (step if state.flying else -step), 0, 1)
  if state.flight > 0 {
    state.flight_ticks += 1
  }
}

turn_between :: proc(state: ^State, fraction: f32) -> shared.Turn {
  from, to := state.turn_previous, state.turn
  return {
    yaw = math.lerp(from.yaw, to.yaw, fraction),
    tilt = math.lerp(from.tilt, to.tilt, fraction),
    zoom = math.lerp(from.zoom, to.zoom, fraction),
  }
}

@(private = "file")
limit_camera :: proc(place: [2]f32) -> [2]f32 {
  return linalg.clamp(place, CAMERA_LOW, CAMERA_LIMIT)
}

@(private = "file")
change :: proc(state: ^State, row: Row, step: int) {
  if !row_works(state, row) {
    return
  }
  switch row {
  case .Weather:
    weather_choose(state, wrap(state.sky.choice, step))
    state.save.weather = u32(state.sky.choice)
    save_change(state)
  case .Palette:
    state.palette = wrap(state.palette, step)
  case .Rate:
    state.rate = wrap(state.rate, step)
  case .Resolution:
    state.resolution = wrap(state.resolution, step)
  case .Dither, .Shadows, .Occlusion, .See_Through:
    state.features ~= {row_feature(row)}
  case .Turn:
    state.turning = !state.turning
    state.spinning = false
    state.flying = false
    state.panel = false
  case .Raider:
    fight_switch(state)
  }
  state.changes += 1
}

row_works :: proc(state: ^State, row: Row) -> bool {
  #partial switch row {
  case .Weather, .Raider:
    return state.online.role == .Alone
  }
  return true
}

row_feature :: proc(row: Row) -> shared.Feature {
  #partial switch row {
  case .Dither:
    return .Dither
  case .Shadows:
    return .Shadows
  case .Occlusion:
    return .Occlusion
  }
  return .See_Through
}

@(private = "file")
wrap :: proc(value: $T, step: int) -> T {
  count := len(T)
  return T((int(value) + step + count) % count)
}

@(private = "file")
pin :: proc(state: ^State, code: u64) {
  code := code
  digit :: proc(code: ^u64, count: int) -> int {
    value := int(code^ % u64(count))
    code^ /= u64(count)
    return value
  }
  state.pinned = true
  mood := shared.Mood(digit(&code, len(shared.Mood)))
  state.palette = shared.Palette_Choice(digit(&code, len(shared.Palette_Choice)))
  state.rate = shared.Rate_Choice(digit(&code, len(shared.Rate_Choice)))
  state.resolution = shared.Resolution(digit(&code, len(shared.Resolution)))
  off := transmute(shared.Features)u32(digit(&code, 1 << len(shared.Feature)))
  state.features = shared.ALL_FEATURES - off
  state.exhibit = Exhibit(digit(&code, len(Exhibit)))
  place := digit(&code, CAMERA_PLACES)
  if place > 0 && place <= len(LEVEL_VIEWS) {
    center := limit_camera(hex_place(LEVEL_VIEWS[place - 1]))
    state.camera = {center, center, center, false}
  }
  pose := digit(&code, TURN_POSES)
  if pose == 1 {
    state.turning, state.spinning = true, true
  } else if pose == TURN_SHOW {
    state.showing = true
  } else if pose > 1 {
    index := pose - 2
    state.turning = true
    state.turn.yaw = f32(index % TURN_DIRECTIONS) * math.TAU / TURN_DIRECTIONS
    if state.turn.yaw > math.PI {
      state.turn.yaw -= math.TAU
    }
    state.turn.tilt = TILT_LOW if index < TURN_DIRECTIONS else 0.35
    state.turn_previous = state.turn
  }
  state.sky.choice = weather_held(shared.Weather(digit(&code, len(shared.Weather))))
  state.actors[PLAYER].character = Character(digit(&code, len(Character)))
  hour := digit(&code, DAY_HOURS + 1)
  day := digit(&code, PINNED_DAYS)
  state.day_start = day * DAY_TICKS + (hour - 1 if hour > 0 else MOOD_HOURS[mood]) * HOUR_TICKS
  state.outfit = Outfit(digit(&code, len(Outfit)))
}

state_is_valid :: proc(state: ^State) -> bool {
  for index in 0 ..< actor_count(state) {
    id := Actor_Id(index)
    actor := actor_at(state, id)
    if actor.activity in OUT_OF_PLAY {
      continue
    }
    if !level_is_open(actor.hex) || !level_is_open(actor_next(actor)) {
      return false
    }
    if is_occupied(state, actor.hex, id) || actor.units < 0 || actor.units > FIDGET_UNITS {
      return false
    }
  }
  for id in FIGHTERS {
    actor := &state.actors[id]
    if actor.health < 0 || actor.health > FULL_HEALTH[id] {
      return false
    }
    if actor.shells < 0 || actor.shells > FULL_SHELLS {
      return false
    }
  }
  if state.fight.points < 0 || state.fight.points > ACTION_POINTS {
    return false
  }
  sky := &state.sky
  if sky.strikes < 0 || sky.strike.tick > state.tick || !(abs(sky.strike.side) <= 1) {
    return false
  }
  for value in ([?]f32{sky.clouds, sky.rain, sky.wind, sky.wetness, sky.strike.away}) {
    if !(value >= 0 && value <= 1) {
      return false
    }
  }
  limited := limit_camera(state.camera.value)
  return !math.is_nan(state.camera.value.x) && limited == state.camera.value
}

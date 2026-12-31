package game

import "core:slice"

import "../protocol"
import "../shared"

@(private = "file")
MOMENT_LIMIT :: 8
@(private = "file")
MOMENTS_LATE :: 3
@(private = "file")
CLOCK_SLACK_TICKS :: shared.TICKS_PER_SECOND / 4
SPEECH_LIMIT :: 32
@(private = "file")
SPEECH_TICKS :: 2 * shared.TICKS_PER_SECOND
@(private = "file")
SPEECH_BURST :: 3
@(private = "file")
SPEECH_BURST_SERVER :: SPEECH_BURST + 1

Role :: enum u8 {
  Alone,
  Server,
  Client,
}

Speech :: struct {
  who:   Actor_Id,
  name:  protocol.Name,
  words: protocol.Words,
  tick:  u64,
}

Online :: struct {
  role:    Role,
  status:  shared.Online_Status,
  hello:   Maybe(protocol.Hello),
  wanted:  Maybe(protocol.Walk),
  me:      Actor_Id,
  known:   [ACTORS]protocol.Actor,
  camp:    protocol.Camp,
  flare:   u64,
  alarm:   u64,
  sky:     protocol.Sky,
  next:    shared.Weather,
  tick:    u64,
  newest:  u64,
  moments: [MOMENT_LIMIT]protocol.Snapshot,
  first:   int,
  count:   int,
  wait:    int,
  shown:   bool,
  said:    Maybe(protocol.Words),
  say_at:  u64,
  heard:   [SPEECH_LIMIT]Speech,
  hears:   int,
}

server_init :: proc(state: ^State, seed: u64) {
  state_init(state, seed % PINNED_SEEDS)
  state.online.role = .Server
  state.fight.on = false
  set_activity(&state.actors[PLAYER], .Away)
  known_clear(state)
}

@(private = "file")
known_clear :: proc(state: ^State) {
  for &known, id in state.online.known {
    known = {
      id       = u32(id),
      activity = u32(Activity.Away),
    }
  }
}

guest_add :: proc(
  state: ^State,
  hello: ^protocol.Hello,
) -> (
  id: Actor_Id,
  reason: protocol.Reason,
) {
  if hello.version != protocol.VERSION {
    return {}, .Version
  }
  name := string(hello.name[:])
  if !protocol.name_is_valid(name) {
    return {}, .Name
  }
  if hello.character >= len(Character) {
    return {}, .Character
  }
  slot := -1
  for &guest, index in state.guests {
    if guest.activity == .Away {
      slot = index if slot < 0 else slot
    } else if string(state.names[index][:]) == name {
      return {}, .Name_Taken
    }
  }
  if slot < 0 {
    return {}, .Full
  }
  hex, ok := free_place(state, LEVEL_STARTS[PLAYER].hex)
  if !ok {
    return {}, .Full
  }
  guest := &state.guests[slot]
  guest^ = {
    hex       = hex,
    facing    = LEVEL_STARTS[PLAYER].facing,
    character = Character(hello.character),
  }
  state.names[slot] = hello.name
  state.guest_slots = max(state.guest_slots, slot + 1)
  return Actor_Id(len(Actor_Id) + slot), .None
}

guest_remove :: proc(state: ^State, id: Actor_Id) {
  actor_halt(actor_at(state, id), .Away)
  if state.cat.friend == id {
    state.cat.friend = PLAYER
    state.cat.follow_until = 0
  }
}

guest_order :: proc(state: ^State, id: Actor_Id, index: u32, runs := false) {
  if index < COLUMNS * ROWS {
    order_send(state, id, hex_at(int(index)), runs)
  }
}

guest_say :: proc(state: ^State, words: ^protocol.Words, say_at: ^u64) -> bool {
  if !protocol.words_are_valid(string(words[:])) {
    return false
  }
  return speech_take(say_at, state.tick, SPEECH_BURST_SERVER)
}

@(private = "file")
speech_is_ready :: proc(say_at, tick: u64, burst: u64) -> bool {
  return say_at <= tick + (burst - 1) * SPEECH_TICKS
}

@(private = "file")
speech_take :: proc(say_at: ^u64, tick: u64, burst: u64) -> bool {
  if !speech_is_ready(say_at^, tick, burst) {
    return false
  }
  say_at^ = max(say_at^, tick) + SPEECH_TICKS
  return true
}

@(private = "file")
free_place :: proc(state: ^State, start: Hex) -> (hex: Hex, ok: bool) {
  taken := board_people(state)
  queue: [COLUMNS * ROWS]Hex
  seen: [COLUMNS * ROWS]bool
  queue[0] = start
  seen[hex_index(start)] = true
  count := 1
  for at := 0; at < count; at += 1 {
    place := queue[at]
    if !board_has(&taken, place) {
      if has_room(&taken, place) {
        return place, true
      }
      if !ok {
        hex = place
        ok = true
      }
    }
    for direction in Direction {
      next := hex_next(place, direction)
      if level_is_open(next) && !seen[hex_index(next)] {
        seen[hex_index(next)] = true
        queue[count] = next
        count += 1
      }
    }
  }
  return hex, ok
}

@(private = "file")
has_room :: proc(taken: ^Board, hex: Hex) -> bool {
  for direction in Direction {
    next := hex_next(hex, direction)
    if board_has(taken, next) {
      return false
    }
  }
  return true
}

@(private = "file")
player_of :: proc(state: ^State, id: Actor_Id) -> protocol.Player {
  guest := guest_at(state, id)
  return {id = u32(id), name = guest_name(state, id)^, character = u32(guest.character)}
}

roster_take :: proc(state: ^State) -> (roster: protocol.Roster) {
  for index in len(Actor_Id) ..< actor_count(state) {
    if actor_at(state, Actor_Id(index)).activity != .Away {
      append(&roster.players, player_of(state, Actor_Id(index)))
    }
  }
  return roster
}

roster_of :: proc(state: ^State, id: Actor_Id) -> (roster: protocol.Roster) {
  append(&roster.players, player_of(state, id))
  return roster
}

@(private = "file")
camp_take :: proc(state: ^State) -> (camp: protocol.Camp) {
  for count in state.uses {
    append(&camp.uses, u32(count))
  }
  camp.lamp_on = state.lamp_on
  camp.station = u32(state.station)
  camp.pets = u32(state.cat.pets)
  return camp
}

@(private = "file")
camp_is_same :: proc(a, b: ^protocol.Camp) -> bool {
  return(
    slice.equal(a.uses[:], b.uses[:]) &&
    a.lamp_on == b.lamp_on &&
    a.station == b.station &&
    a.pets == b.pets \
  )
}

@(private = "file")
share_of :: proc(value: f32) -> u32 {
  return u32(value * protocol.WHOLE_SHARE + 0.5)
}

@(private = "file")
value_of :: proc(share: u32) -> f32 {
  return f32(share) / protocol.WHOLE_SHARE
}

@(private = "file")
sky_take :: proc(state: ^State) -> protocol.Sky {
  sky := &state.sky
  taken := protocol.Sky {
    day_start  = u32(state.day_start),
    weather    = u32(sky.kind),
    next       = u32(weather_forecast(state)),
    clouds     = share_of(sky.clouds),
    rain       = share_of(sky.rain),
    wind       = share_of(sky.wind),
    wetness    = share_of(sky.wetness),
    strikes    = u32(sky.strikes),
    date_start = u32(state.date_start),
  }
  if sky.strikes > 0 {
    taken.strike_age = u32(min(state.tick - sky.strike.tick, u64(max(u32))))
    taken.strike_away = share_of(sky.strike.away)
    taken.strike_side = share_of((sky.strike.side + 1) / 2)
  }
  return taken
}

@(private = "file")
sky_is_same :: proc(a, b: ^protocol.Sky) -> bool {
  return(
    a.day_start == b.day_start &&
    a.date_start == b.date_start &&
    a.weather == b.weather &&
    a.next == b.next &&
    a.strikes == b.strikes \
  )
}

@(private = "file")
flare_left :: proc(state: ^State) -> u32 {
  return u32(state.flare_until - state.tick) if is_flaring(state) else 0
}

@(private = "file")
actor_take :: proc(state: ^State, id: Actor_Id) -> protocol.Actor {
  actor := actor_at(state, id)
  if actor.activity == .Away {
    return {id = u32(id), activity = u32(Activity.Away)}
  }
  moment := protocol.Actor {
    id       = u32(id),
    hex      = u32(hex_index(actor.hex)),
    facing   = u32(actor.facing),
    activity = u32(actor.activity),
    units    = u32(actor.units),
    stride   = u32(actor.stride),
  }
  if goal, ok := actor.goal.?; ok {
    moment.goal_plus_one = u32(hex_index(goal)) + 1
  }
  return moment
}

snapshot_full :: proc(state: ^State) -> protocol.Snapshot {
  camp := camp_take(state)
  camp.flare_ticks = flare_left(state)
  camp.alarm_ticks = alarm_left(state)
  snapshot := protocol.Snapshot {
    tick = state.tick,
    camp = camp,
    sky  = sky_take(state),
  }
  for &known in state.online.known {
    if Activity(known.activity) != .Away {
      append(&snapshot.actors, known)
    }
  }
  return snapshot
}

snapshot_take :: proc(state: ^State) -> protocol.Snapshot {
  online := &state.online
  snapshot := protocol.Snapshot {
    tick = state.tick,
  }
  camp := camp_take(state)
  is_same := online.flare == state.flare_until && online.alarm == state.alarm_until
  if !is_same || !camp_is_same(&camp, &online.camp) {
    online.camp = camp
    online.flare = state.flare_until
    online.alarm = state.alarm_until
    camp.flare_ticks = flare_left(state)
    camp.alarm_ticks = alarm_left(state)
    snapshot.camp = camp
  }
  sky := sky_take(state)
  if !sky_is_same(&sky, &online.sky) {
    online.sky = sky
    snapshot.sky = sky
  }
  known_predict(state)
  for index in 0 ..< actor_count(state) {
    known := &online.known[index]
    moment := actor_take(state, Actor_Id(index))
    if moment == known^ {
      continue
    }
    known.facing = moment.facing
    if moment == known^ {
      append(&snapshot.turns, protocol.Turn{moment.id, moment.facing})
    } else {
      known^ = moment
      append(&snapshot.actors, moment)
    }
  }
  return snapshot
}

@(private = "file")
known_predict :: proc(state: ^State) {
  units := u32(UNITS_PER_SECOND / shared.RATES[shared.Rate_Choice{}])
  for &known in state.online.known {
    switch Activity(known.activity) {
    case .Stand, .Down, .Away:
    case .Sleep, .Play, .Love, .Talk:
      known.units = (known.units + units) % FIDGET_UNITS
    case .Fidget, .Work, .Use, .Shoot, .Reload, .Hurt, .Fall:
      known.units = min(known.units + units, FIDGET_UNITS)
    case .Walk, .Run:
      known.units += units * u32(activity_pace(Activity(known.activity)))
      known.stride = (known.stride + units) % WALK_UNITS
      if known.units >= UNITS_PER_HEX {
        known.units -= UNITS_PER_HEX
        next := hex_next(hex_at(int(known.hex)), Direction(known.facing))
        if hex_is_inside(next) {
          known.hex = u32(hex_index(next))
        }
      }
    }
  }
}

#assert(len(Spot_Kind) <= protocol.MAX_USES)
#assert(COLUMNS * ROWS < protocol.MAX_HEXES)
#assert(len(Direction) <= protocol.MAX_FACINGS)
#assert(len(Activity) <= protocol.MAX_ACTIVITIES)
#assert(FIDGET_UNITS < protocol.MAX_UNITS)
#assert(WALK_UNITS <= protocol.MAX_STRIDES)

online_join :: proc(state: ^State, name: string, character: u32) {
  save, save_revision, moment := state.save, state.save_revision, moment_now(state)
  date := date_now(state)
  weather := state.sky.choice
  state_init(state, state.seed % PINNED_SEEDS)
  state.save, state.save_revision = save, save_revision
  moment_set(state, moment)
  state.date_start = date
  state.sky.choice = weather
  weather_settle(state)
  state.fight.on = false
  for &actor in state.actors {
    set_activity(&actor, .Away)
  }
  known_clear(state)
  online := &state.online
  online.role = .Client
  online.status.state = .Joining
  made, ok := protocol.name_make(name)
  if !ok {
    online_refuse(state, .Name)
    return
  }
  online.hello = protocol.Hello {
    version   = protocol.VERSION,
    name      = made,
    character = character,
  }
}

online_say :: proc(state: ^State, text: string) -> bool {
  online := &state.online
  if online.status.state != .Playing || online.said != nil {
    return false
  }
  words := protocol.words_make(text) or_return
  speech_take(&online.say_at, state.tick, SPEECH_BURST) or_return
  online.said = words
  return true
}

online_can_say :: proc(state: ^State) -> bool {
  online := &state.online
  if online.status.state != .Playing || online.said != nil {
    return false
  }
  return speech_is_ready(online.say_at, state.tick, SPEECH_BURST)
}

online_send :: proc(state: ^State, data: []u8) -> []u8 {
  online := &state.online
  if hello, ok := online.hello.?; ok {
    online.hello = nil
    return protocol.client_encode(hello, data)
  }
  if walk, ok := online.wanted.?; ok {
    online.wanted = nil
    return protocol.client_encode(walk, data)
  }
  if words, ok := online.said.?; ok {
    online.said = nil
    return protocol.client_encode(protocol.Say{words}, data)
  }
  return nil
}

online_receive :: proc(state: ^State, data: []u8) -> bool {
  online := &state.online
  if online.role != .Client {
    return false
  }
  message: protocol.Server_Message
  protocol.server_decode(data, &message) or_return
  switch &body in message {
  case protocol.Welcome:
    if body.version != protocol.VERSION {
      online_refuse(state, .Version, body.version)
      return true
    }
    if body.you >= ACTORS || !is_guest(Actor_Id(body.you)) {
      return false
    }
    online.me = Actor_Id(body.you)
    online.status.state = .Playing
  case protocol.Refusal:
    online_refuse(state, body.reason, body.version)
  case protocol.Roster:
    return roster_apply(state, &body)
  case protocol.Snapshot:
    if online.status.state != .Playing {
      return true
    }
    snapshot_is_valid(&body) or_return
    if body.tick < online.newest {
      return false
    }
    online.newest = body.tick
    if online.count == MOMENT_LIMIT {
      moment_apply(state)
    }
    online.moments[(online.first + online.count) % MOMENT_LIMIT] = body
    online.count += 1
  case protocol.Speech:
    if online.status.state != .Playing {
      return true
    }
    return speech_hear(state, &body)
  }
  return true
}

@(private = "file")
speech_hear :: proc(state: ^State, speech: ^protocol.Speech) -> bool {
  if speech.id >= ACTORS || !is_guest(Actor_Id(speech.id)) {
    return false
  }
  if !protocol.words_are_valid(string(speech.words[:])) {
    return false
  }
  online := &state.online
  heard := &online.heard[online.hears % SPEECH_LIMIT]
  heard^ = {
    who   = actor_of(state, speech.id),
    words = speech.words,
    tick  = state.tick,
  }
  if is_guest(heard.who) {
    heard.name = guest_name(state, heard.who)^
  }
  online.hears += 1
  return true
}

@(private = "file")
online_refuse :: proc(state: ^State, reason: protocol.Reason, server_version: u32 = 0) {
  refusal := shared.Online_Refusal(reason)
  if reason == .Version && server_version < protocol.VERSION {
    refusal = .Server_Old
  }
  state.online.status = {.Refused, refusal}
}

#assert(int(shared.Online_Refusal.Server_Old) == len(protocol.Reason))

@(private = "file")
moment_apply :: proc(state: ^State) {
  online := &state.online
  snapshot_apply(state, &online.moments[online.first])
  online.first = (online.first + 1) % MOMENT_LIMIT
  online.count -= 1
}

@(private)
online_step :: proc(state: ^State) {
  online := &state.online
  if online.wait > 0 {
    online.wait -= 1
  }
  if online.wait > 0 || online.count == 0 {
    return
  }
  for online.count > MOMENTS_LATE {
    moment_apply(state)
  }
  moment_apply(state)
  online.wait = shared.TICKS_PER_SECOND / shared.RATES[shared.Rate_Choice{}]
}

@(private = "file")
actor_of :: proc(state: ^State, id: u32) -> Actor_Id {
  return PLAYER if Actor_Id(id) == state.online.me else Actor_Id(id)
}

@(private = "file")
roster_apply :: proc(state: ^State, roster: ^protocol.Roster) -> bool {
  for player in roster.players {
    if player.id >= ACTORS || !is_guest(Actor_Id(player.id)) {
      return false
    }
    if player.character >= len(Character) {
      return false
    }
  }
  for player in roster.players {
    id := actor_of(state, player.id)
    actor_at(state, id).character = Character(player.character)
    if is_guest(id) {
      guest_name(state, id)^ = player.name
      state.guest_slots = max(state.guest_slots, int(id) - len(Actor_Id) + 1)
    }
  }
  return true
}

@(private = "file")
snapshot_is_valid :: proc(snapshot: ^protocol.Snapshot) -> bool {
  for actor in snapshot.actors {
    if actor.id >= ACTORS || actor.hex >= COLUMNS * ROWS {
      return false
    }
    if actor.facing >= len(Direction) || actor.activity >= len(Activity) {
      return false
    }
    if actor.units > FIDGET_UNITS || actor.stride >= WALK_UNITS {
      return false
    }
    if actor.goal_plus_one > COLUMNS * ROWS {
      return false
    }
  }
  for turn in snapshot.turns {
    if turn.id >= ACTORS || turn.facing >= len(Direction) {
      return false
    }
  }
  if sky, has_sky := &snapshot.sky.?; has_sky {
    sky_is_valid(sky, snapshot.tick) or_return
  }
  camp, given := &snapshot.camp.?
  if !given {
    return true
  }
  if len(camp.uses) != len(Spot_Kind) || camp.station >= len(Station) {
    return false
  }
  return camp.flare_ticks <= FLARE_TICKS && camp.alarm_ticks <= ALARM_TICKS
}

@(private = "file")
sky_is_valid :: proc(sky: ^protocol.Sky, tick: u64) -> bool {
  if sky.day_start >= TIME_LIMIT || sky.date_start >= TIME_LIMIT {
    return false
  }
  if sky.weather >= len(shared.Weather) || sky.next >= len(shared.Weather) {
    return false
  }
  shares := [?]u32{sky.clouds, sky.rain, sky.wind, sky.wetness, sky.strike_away, sky.strike_side}
  for share in shares {
    if share > protocol.WHOLE_SHARE {
      return false
    }
  }
  return sky.strikes <= u32(max(i32)) && u64(sky.strike_age) <= tick
}

@(private = "file")
clock_follow :: proc(state: ^State, tick: u64) {
  gap := max(tick, state.tick) - min(tick, state.tick)
  if state.online.shown && gap <= CLOCK_SLACK_TICKS {
    return
  }
  flare := state.flare_until - state.tick if is_flaring(state) else 0
  alarm := alarm_left(state)
  age := min(state.tick - state.sky.strike.tick, tick)
  for &speech in state.online.heard {
    speech.tick = tick - min(state.tick - speech.tick, tick)
  }
  state.online.say_at = tick + max(state.online.say_at, state.tick) - state.tick
  state.tick = tick
  state.flare_until = tick + flare if flare > 0 else 0
  state.alarm_until = tick + u64(alarm) if alarm > 0 else 0
  state.sky.strike.tick = tick - age
}

@(private = "file")
sky_show :: proc(state: ^State, shown: ^protocol.Sky) {
  sky := &state.sky
  state.day_start = int(shown.day_start)
  state.date_start = int(shown.date_start)
  state.online.next = shared.Weather(shown.next)
  sky.kind = shared.Weather(shown.weather)
  sky.choice = weather_held(sky.kind)
  sky.clouds = value_of(shown.clouds)
  sky.rain = value_of(shown.rain)
  sky.wind = value_of(shown.wind)
  sky.wetness = value_of(shown.wetness)
  sky.strikes = int(shown.strikes)
  sky.strike = {
    tick = state.tick - min(u64(shown.strike_age), state.tick),
    away = value_of(shown.strike_away),
    side = value_of(shown.strike_side) * 2 - 1,
  }
}

@(private = "file")
snapshot_apply :: proc(state: ^State, snapshot: ^protocol.Snapshot) {
  clock_follow(state, snapshot.tick)
  if sky, changed := &snapshot.sky.?; changed {
    sky_show(state, sky)
  } else {
    passed := min(snapshot.tick - state.online.tick, shared.TICKS_PER_SECOND)
    for _ in 0 ..< passed {
      weather_change(&state.sky)
    }
  }
  state.online.tick = snapshot.tick
  known_predict(state)
  for moment in snapshot.actors {
    state.online.known[moment.id] = moment
  }
  for turn in snapshot.turns {
    state.online.known[turn.id].facing = turn.facing
  }
  for &known in state.online.known {
    actor_show(state, &known)
  }
  state.online.shown = true
  camp, given := &snapshot.camp.?
  if !given {
    return
  }
  for count, index in camp.uses {
    state.uses[Spot_Kind(index)] = int(count)
  }
  state.lamp_on = camp.lamp_on
  state.station = Station(camp.station)
  state.flare_until = state.tick + u64(camp.flare_ticks) if camp.flare_ticks > 0 else 0
  state.alarm_until = state.tick + u64(camp.alarm_ticks) if camp.alarm_ticks > 0 else 0
  state.cat.pets = int(camp.pets)
}

@(private = "file")
actor_show :: proc(state: ^State, moment: ^protocol.Actor) {
  id := actor_of(state, moment.id)
  actor := actor_at(state, id)
  activity := Activity(moment.activity)
  if activity == .Away {
    if actor.activity != .Away && moment.id != u32(PLAYER) {
      actor_halt(actor, .Away)
    }
    return
  }
  arrives := id == PLAYER && actor.activity == .Away
  set_activity(actor, activity)
  actor.hex = hex_at(int(moment.hex))
  actor.facing = Direction(moment.facing)
  actor.units = i16(moment.units)
  actor.stride = i16(moment.stride)
  actor.goal = nil
  if moment.goal_plus_one > 0 {
    actor.goal = hex_at(int(moment.goal_plus_one) - 1)
  }
  if is_guest(id) {
    state.guest_slots = max(state.guest_slots, int(id) - len(Actor_Id) + 1)
  }
  if arrives {
    camera_show(state, actor_place(actor))
  }
}

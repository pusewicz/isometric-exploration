package game

import "../shared"

ACTION_POINTS :: 8
WALK_COST :: 1
SHOT_COST :: 4
RELOAD_COST :: 3
FULL_SHELLS :: 2
SIGHT_RANGE :: 14
CLOSE_RANGE :: 3
CLOSE_CHANCE :: 95
FAR_CHANCE_LOSS :: 9
COVER_CHANCE_LOSS :: 30
LEAST_CHANCE :: 5
LEAST_CLOSE_DAMAGE :: 6
MOST_CLOSE_DAMAGE :: 10
HEXES_PER_DAMAGE_LOSS :: 2
LEAST_DAMAGE :: 2
RAIDER_FIRST_SECONDS :: 20
RAIDER_JITTER_SECONDS :: 20
RAIDER_AGAIN_SECONDS :: 5
RAIDER_THINK_TICKS :: shared.TICKS_PER_SECOND / 2
LOST_TICKS :: 3 * shared.TICKS_PER_SECOND

@(private = "file")
RANDOM_SALT :: 0x5a17f1a7
@(private = "file")
STEP_VALUE :: 2
@(private = "file")
COVER_VALUE :: 15
@(private = "file")
NO_SIGHT_VALUE :: -1000
@(private = "file")
GOOD_CHANCE :: 40
@(private = "file")
HIDE_RANGE :: 12
@(private = "file")
HIDE_ROOM :: 4
@(private = "file")
FAR :: max(int)

@(rodata)
FULL_HEALTH := #partial [Actor_Id]int {
  PLAYER  = 30,
  .Raider = 24,
}

FIGHTERS :: bit_set[Actor_Id;u16]{PLAYER, .Raider}
OUT_OF_PLAY :: bit_set[Activity;u16]{.Away, .Down}
RESTING :: bit_set[Activity;u16]{.Stand, .Fidget, .Away, .Down, .Sleep, .Play, .Love, .Work, .Talk}

Fight_Phase :: enum u8 {
  Quiet,
  Fighting,
  Lost,
}

Shot :: struct {
  shooter: Actor_Id,
  from:    Hex,
  target:  Hex,
  hit:     bool,
  damage:  int,
  tick:    u64,
}

Fight :: struct {
  on:       bool,
  phase:    Fight_Phase,
  random:   Random,
  comes_at: u64,
  turn:     Actor_Id,
  points:   int,
  think:    int,
  lost_at:  u64,
  starts:   [Actor_Id]Start,
  hidden:   bit_set[Actor_Id;u16],
  shots:    int,
  shot:     Shot,
  reloads:  int,
  wins:     int,
  losses:   int,
}

Refusal :: enum u8 {
  None,
  Busy,
  Here,
  No_Way,
  No_Sight,
  No_Shells,
  No_Points,
}

Offer :: struct {
  kind:    Decision_Kind,
  cost:    int,
  chance:  int,
  refusal: Refusal,
}

Decision_Kind :: enum u8 {
  End_Turn,
  Walk,
  Shoot,
  Reload,
}

Decision :: struct {
  kind: Decision_Kind,
  hex:  Hex,
}

@(private)
FIGHT_ROOM :: [2]f32{0.5, 0.6}

@(private)
fight_lean :: proc(state: ^State) -> [2]f32 {
  return (actor_place(&state.actors[.Raider]) - actor_place(&state.actors[PLAYER])) / 2
}

@(private)
fight_init :: proc(state: ^State) {
  fight := &state.fight
  fight.on = !state.pinned
  fight.random.state = state.seed ~ RANDOM_SALT
  jitter := random_below(&fight.random, RAIDER_JITTER_SECONDS * shared.TICKS_PER_SECOND)
  fight.comes_at = u64(RAIDER_FIRST_SECONDS * shared.TICKS_PER_SECOND + jitter)
  set_activity(&state.actors[.Raider], .Away)
  for id in FIGHTERS {
    fighter_refresh(state, id)
  }
}

@(private)
fight_switch :: proc(state: ^State) {
  fight := &state.fight
  fight.on = !fight.on
  fight.comes_at = state.tick + RAIDER_AGAIN_SECONDS * shared.TICKS_PER_SECOND
  if fight.on {
    return
  }
  actor_halt(&state.actors[.Raider], .Away)
  if fight.phase != .Quiet {
    actor_halt(&state.actors[PLAYER], .Stand)
    fight_end(state)
  }
}

fight_enemy :: proc(id: Actor_Id) -> Actor_Id {
  return .Raider if id == PLAYER else PLAYER
}

fight_is_busy :: proc(state: ^State) -> bool {
  for id in FIGHTERS {
    if state.actors[id].activity not_in RESTING {
      return true
    }
  }
  return false
}

fight_may_act :: proc(state: ^State, id: Actor_Id) -> bool {
  return state.fight.phase == .Fighting && state.fight.turn == id && !fight_is_busy(state)
}

hit_chance :: proc(from, target: Hex) -> int {
  distance := hex_distance(from, target)
  sight := sight_between(from, target)
  if !sight.clear || distance > SIGHT_RANGE {
    return 0
  }
  chance := CLOSE_CHANCE - FAR_CHANCE_LOSS * max(distance - CLOSE_RANGE, 0)
  if sight.cover {
    chance -= COVER_CHANCE_LOSS
  }
  return max(chance, LEAST_CHANCE)
}

damage_range :: proc(distance: int) -> (least, most: int) {
  loss := max(distance - CLOSE_RANGE, 0) / HEXES_PER_DAMAGE_LOSS
  return max(LEAST_CLOSE_DAMAGE - loss, LEAST_DAMAGE), max(MOST_CLOSE_DAMAGE - loss, LEAST_DAMAGE)
}

fight_can_shoot :: proc(state: ^State, id: Actor_Id) -> bool {
  return shot_offer(state, id).refusal == .None
}

shot_offer :: proc(state: ^State, id: Actor_Id) -> Offer {
  shooter, target := &state.actors[id], &state.actors[fight_enemy(id)]
  offer := Offer {
    kind   = .Shoot,
    cost   = SHOT_COST,
    chance = hit_chance(shooter.hex, target.hex),
  }
  if !fight_may_act(state, id) || target.activity in OUT_OF_PLAY {
    offer.refusal = .Busy
  } else if offer.chance == 0 {
    offer.refusal = .No_Sight
  } else if shooter.shells == 0 {
    offer.refusal = .No_Shells
  } else if state.fight.points < SHOT_COST {
    offer.refusal = .No_Points
  }
  return offer
}

fight_offer :: proc(state: ^State, hex: Hex) -> Offer {
  if hex == state.actors[.Raider].hex {
    return shot_offer(state, PLAYER)
  }
  offer := Offer {
    kind = .Walk,
  }
  if !fight_may_act(state, PLAYER) {
    offer.refusal = .Busy
    return offer
  }
  if hex == state.actors[PLAYER].hex {
    offer.refusal = .Here
    return offer
  }
  ok: bool
  offer.cost, ok = fight_walk_cost(state, PLAYER, hex)
  if !ok {
    offer.refusal = .No_Points if offer.cost > 0 else .No_Way
  }
  return offer
}

fight_can_reload :: proc(state: ^State, id: Actor_Id) -> bool {
  return(
    fight_may_act(state, id) &&
    state.fight.points >= RELOAD_COST &&
    state.actors[id].shells < FULL_SHELLS \
  )
}

fight_walk_cost :: proc(state: ^State, id: Actor_Id, hex: Hex) -> (cost: int, ok: bool) {
  actor := &state.actors[id]
  if !fight_may_act(state, id) || hex == actor.hex || !level_is_open(hex) {
    return 0, false
  }
  path: Path
  path_find(state, actor.hex, hex, id, &path) or_return
  cost = len(path) * WALK_COST
  return cost, cost <= state.fight.points
}

@(private)
fight_order :: proc(state: ^State, hex: Hex, runs: bool) {
  offer := fight_offer(state, hex)
  if offer.refusal != .None {
    return
  }
  if offer.kind == .Shoot {
    shoot(state, PLAYER)
    accept(state)
  } else if actor_send(state, PLAYER, hex, nil, runs = runs) {
    accept(state)
  }
}

@(private)
fight_press :: proc(state: ^State, pressed: shared.Actions) {
  if .Reload in pressed && fight_can_reload(state, PLAYER) {
    reload(state, PLAYER)
    accept(state)
  } else if .End_Turn in pressed && fight_may_act(state, PLAYER) {
    turn_start(state, .Raider)
    accept(state)
  }
}

@(private)
fight_step :: proc(state: ^State) {
  switch state.fight.phase {
  case .Quiet:
    quiet_step(state)
  case .Fighting:
    fighting_step(state)
  case .Lost:
    if state.tick - state.fight.lost_at >= LOST_TICKS {
      fight_again(state)
    }
  }
}

@(private)
fight_pay_step :: proc(state: ^State, id: Actor_Id) -> bool {
  if state.fight.phase != .Fighting || id not_in FIGHTERS {
    return true
  }
  if state.fight.points < WALK_COST {
    return false
  }
  state.fight.points -= WALK_COST
  return true
}

@(private)
shot_land :: proc(state: ^State, id: Actor_Id) {
  fight := &state.fight
  shooter, target := &state.actors[id], &state.actors[fight_enemy(id)]
  fight.shot = {
    shooter = id,
    from    = shooter.hex,
    target  = target.hex,
    hit     = random_below(&fight.random, 100) < hit_chance(shooter.hex, target.hex),
    tick    = state.tick,
  }
  fight.shots += 1
  if !fight.shot.hit {
    return
  }
  least, most := damage_range(hex_distance(shooter.hex, target.hex))
  fight.shot.damage = least + random_below(&fight.random, most - least + 1)
  target.health = max(target.health - fight.shot.damage, 0)
  set_activity(target, .Hurt if target.health > 0 else .Fall)
}

@(private)
reload_end :: proc(state: ^State, id: Actor_Id) {
  state.actors[id].shells = FULL_SHELLS
}

fight_decide :: proc(state: ^State, id: Actor_Id) -> Decision {
  actor, target := &state.actors[id], &state.actors[fight_enemy(id)]
  points := state.fight.points
  if actor.shells == 0 || points < SHOT_COST {
    return reload_or_end(state, id)
  }
  best := actor.hex
  value := place_value(actor.hex, target.hex)
  reach: Reach
  reach_find(state, id, (points - SHOT_COST) / WALK_COST, &reach)
  for steps, index in reach {
    if steps == 0 || steps == NOT_REACHED {
      continue
    }
    hex := hex_at(index)
    if other := place_value(hex, target.hex) - int(steps) * STEP_VALUE; other > value {
      best = hex
      value = other
    }
  }
  if hit_chance(best, target.hex) < GOOD_CHANCE {
    if id == PLAYER && state.fight.losses % 2 == 0 {
      return reload_or_end(state, id)
    }
    if hex, ok := nearer_place(state, id); ok {
      return {kind = .Walk, hex = hex}
    }
  }
  if best != actor.hex {
    return {kind = .Walk, hex = best}
  }
  if hit_chance(actor.hex, target.hex) > 0 {
    return {kind = .Shoot, hex = target.hex}
  }
  return {kind = .End_Turn}
}

@(private = "file")
accept :: proc(state: ^State) {
  state.changes += 1
  state.idle_ticks = 0
  state.camera.follows = true
}

@(private = "file")
fighter_refresh :: proc(state: ^State, id: Actor_Id) {
  actor := &state.actors[id]
  actor.health = FULL_HEALTH[id]
  actor.shells = FULL_SHELLS
}

@(private = "file")
place_value :: proc(hex, target: Hex) -> int {
  chance := hit_chance(hex, target)
  if chance == 0 {
    return NO_SIGHT_VALUE
  }
  return chance + (COVER_VALUE if sight_between(target, hex).cover else 0)
}

@(private = "file")
reload_or_end :: proc(state: ^State, id: Actor_Id) -> Decision {
  return {kind = .Reload if fight_can_reload(state, id) else .End_Turn}
}

@(private = "file")
nearer_place :: proc(state: ^State, id: Actor_Id) -> (hex: Hex, ok: bool) {
  actor := &state.actors[id]
  others := board_others(state, id)
  goal := path_goal(&state.open, &others, actor.hex, state.actors[fight_enemy(id)].hex) or_return
  path: Path
  path_search(&state.open, &others, actor.hex, goal, &path) or_return
  hex = actor.hex
  for direction in path[:min(len(path), state.fight.points / WALK_COST)] {
    hex = hex_next(hex, direction)
  }
  return hex, hex != actor.hex
}

@(private = "file")
quiet_step :: proc(state: ^State) {
  raider, player := &state.actors[.Raider], &state.actors[PLAYER]
  if raider.activity == .Away {
    if state.fight.on && state.tick >= state.fight.comes_at {
      raider_enter(state)
    }
    return
  }
  if raider.activity == .Down {
    return
  }
  if hit_chance(raider.hex, player.hex) > 0 {
    fight_start(state)
    return
  }
  if raider.activity != .Stand {
    return
  }
  if raider.wait > 0 {
    raider.wait -= 1
    return
  }
  raider.wait = RAIDER_THINK_TICKS
  actor_send(state, .Raider, player.hex, nil)
}

@(private = "file")
raider_enter :: proc(state: ^State) {
  player := state.actors[PLAYER].hex
  first := random_below(&state.fight.random, len(LEVEL_ENTRIES))
  for offset in 0 ..< len(LEVEL_ENTRIES) {
    hex := LEVEL_ENTRIES[(first + offset) % len(LEVEL_ENTRIES)]
    if is_occupied(state, hex, .Raider) || hit_chance(hex, player) > 0 {
      continue
    }
    raider := &state.actors[.Raider]
    raider.hex = hex
    raider.facing = direction_towards(hex, player)
    raider.wait = 0
    fighter_refresh(state, .Raider)
    actor_halt(raider, .Stand)
    return
  }
}

@(private = "file")
fight_start :: proc(state: ^State) {
  for &actor, id in state.actors {
    state.fight.starts[id] = {actor_next(&actor), actor.facing}
    actor_stop(&actor)
  }
  for id in FIGHTERS {
    fighter_refresh(state, id)
  }
  fight_begin(state)
}

@(private = "file")
fight_again :: proc(state: ^State) {
  for &actor, id in state.actors {
    if actor.activity == .Away {
      continue
    }
    actor.hex = state.fight.starts[id].hex
    actor.facing = state.fight.starts[id].facing
    actor_halt(&actor, .Stand)
  }
  for id in FIGHTERS {
    fighter_refresh(state, id)
  }
  fight_begin(state)
}

@(private = "file")
fight_begin :: proc(state: ^State) {
  state.fight.phase = .Fighting
  state.fight.hidden = {}
  state.camera.follows = true
  turn_start(state, PLAYER)
}

@(private = "file")
fight_end :: proc(state: ^State) {
  state.fight.phase = .Quiet
  state.fight.points = 0
  fighter_refresh(state, PLAYER)
}

@(private = "file")
turn_start :: proc(state: ^State, id: Actor_Id) {
  state.fight.turn = id
  state.fight.points = ACTION_POINTS
  state.fight.think = RAIDER_THINK_TICKS
}

@(private = "file")
fighting_step :: proc(state: ^State) {
  fight := &state.fight
  others_hide(state)
  if fight_is_busy(state) {
    return
  }
  if state.actors[.Raider].activity == .Down {
    fight.wins += 1
    fight_end(state)
    return
  }
  if state.actors[PLAYER].activity == .Down {
    fight.losses += 1
    fight.phase = .Lost
    fight.lost_at = state.tick
    return
  }
  if fight.points == 0 {
    turn_start(state, fight_enemy(fight.turn))
    return
  }
  if fight.turn == PLAYER {
    return
  }
  if fight.think > 0 {
    fight.think -= 1
    return
  }
  fight.think = RAIDER_THINK_TICKS
  decision := fight_decide(state, .Raider)
  switch decision.kind {
  case .Walk:
    if !actor_send(state, .Raider, decision.hex, nil) {
      turn_start(state, PLAYER)
    }
  case .Shoot:
    shoot(state, .Raider)
  case .Reload:
    reload(state, .Raider)
  case .End_Turn:
    turn_start(state, PLAYER)
  }
}

@(private = "file")
shoot :: proc(state: ^State, id: Actor_Id) {
  actor := &state.actors[id]
  state.fight.points -= SHOT_COST
  actor.shells -= 1
  actor.facing = direction_towards(actor.hex, state.actors[fight_enemy(id)].hex)
  set_activity(actor, .Shoot)
}

@(private = "file")
reload :: proc(state: ^State, id: Actor_Id) {
  state.fight.points -= RELOAD_COST
  state.fight.reloads += 1
  set_activity(&state.actors[id], .Reload)
}

@(private = "file")
others_hide :: proc(state: ^State) {
  for &actor, id in state.actors {
    if id in FIGHTERS || id == .Cart || actor.activity in OUT_OF_PLAY {
      continue
    }
    if id in state.fight.hidden || actor.activity not_in RESTING {
      continue
    }
    state.fight.hidden += {id}
    if hex, ok := hiding_place(state, id); ok {
      actor_send(state, id, hex, nil)
    }
  }
}

@(private = "file")
hiding_place :: proc(state: ^State, id: Actor_Id) -> (best: Hex, ok: bool) {
  reach: Reach
  reach_find(state, id, HIDE_RANGE, &reach)
  nearest := FAR
  places: for steps, index in reach {
    if steps == NOT_REACHED || int(steps) >= nearest {
      continue
    }
    hex := hex_at(index)
    if level_room(hex) < HIDE_ROOM {
      continue
    }
    for watcher in FIGHTERS {
      if sight_between(state.actors[watcher].hex, hex).clear {
        continue places
      }
    }
    best = hex
    nearest = int(steps)
    ok = true
  }
  return best, ok
}

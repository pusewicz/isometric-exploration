#+build !js
#+build !freestanding
package game

import "core:testing"

import "../shared"

@(private = "file")
OPEN_HEX :: Hex{34, 46}

@(private = "file")
fight_create :: proc(player, raider: Hex) -> ^State {
  state := new(State, context.temp_allocator)
  state_init(state, 1)
  state.actors[PLAYER].hex = player
  state.actors[.Raider].hex = raider
  set_activity(&state.actors[.Raider], .Stand)
  state_step(state, {})
  return state
}

@(private = "file")
wait_for_player :: proc(state: ^State) -> bool {
  for _ in 0 ..< 60 * shared.TICKS_PER_SECOND {
    if fight_may_act(state, PLAYER) {
      return true
    }
    state_step(state, {})
  }
  return false
}

@(private = "file")
wait_while_busy :: proc(state: ^State) {
  for _ in 0 ..< 60 * shared.TICKS_PER_SECOND {
    if !fight_is_busy(state) {
      return
    }
    state_step(state, {})
  }
}

@(test)
sight_is_the_same_from_both_ends :: proc(t: ^testing.T) {
  random := Random {
    state = 9,
  }
  clear, closed := 0, 0
  for _ in 0 ..< 20000 {
    a := hex_at(random_below(&random, COLUMNS * ROWS))
    b := hex_at(random_below(&random, COLUMNS * ROWS))
    if !level_is_open(a) || !level_is_open(b) {
      continue
    }
    if !testing.expect_value(t, sight_between(a, b).clear, sight_between(b, a).clear) {
      return
    }
    if sight_between(a, b).clear {
      clear += 1
    } else {
      closed += 1
    }
  }
  testing.expect(t, clear > 0 && closed > 0)
}

@(test)
tall_objects_stop_a_shot_and_low_objects_give_cover :: proc(t: ^testing.T) {
  behind, before := Hex{19, 59}, Hex{21, 59}
  testing.expect(t, level_is_tall({20, 59}))
  testing.expect_value(t, sight_between(behind, before), Sight{})
  testing.expect_value(t, hit_chance(behind, before), 0)
  near, far := Hex{20, 56}, Hex{24, 56}
  testing.expect(t, level_is_low({21, 56}))
  testing.expect_value(t, sight_between(far, near), Sight{clear = true, cover = true})
  testing.expect_value(t, sight_between(near, far), Sight{clear = true})
  testing.expect_value(t, hit_chance(near, far) - hit_chance(far, near), COVER_CHANCE_LOSS)
}

@(test)
water_is_closed_but_gives_no_cover :: proc(t: ^testing.T) {
  count := 0
  for index in 0 ..< COLUMNS * ROWS {
    hex := hex_at(index)
    if !level_is_water(hex) {
      continue
    }
    count += 1
    testing.expect(t, !level_is_open(hex) && !level_is_low(hex) && !level_is_tall(hex))
    west, east := hex_next(hex, .West), hex_next(hex, .East)
    testing.expect_value(t, sight_between(west, east), Sight{clear = true})
  }
  testing.expect(t, count > 0)
}

@(test)
chance_and_damage_fall_with_the_distance :: proc(t: ^testing.T) {
  expected := [?]int{95, 95, 95, 86, 77, 68}
  for chance, index in expected {
    target := Hex{OPEN_HEX.column - i16(index) - 1, OPEN_HEX.row}
    testing.expect_value(t, hit_chance(OPEN_HEX, target), chance)
  }
  testing.expect_value(t, hit_chance({44, 92}, {44 - SIGHT_RANGE, 92}), LEAST_CHANCE)
  testing.expect_value(t, hit_chance({44, 92}, {44 - SIGHT_RANGE - 1, 92}), 0)
  least, most := damage_range(CLOSE_RANGE)
  testing.expect_value(t, [2]int{least, most}, [2]int{6, 10})
  for distance in 1 ..= SIGHT_RANGE {
    next_least, next_most := damage_range(distance)
    testing.expect(t, next_least <= least && next_most <= most)
    testing.expect(t, next_least >= LEAST_DAMAGE && next_least <= next_most)
    least, most = next_least, next_most
  }
}

@(test)
a_fight_starts_when_they_see_each_other :: proc(t: ^testing.T) {
  state := fight_create(OPEN_HEX, {OPEN_HEX.column - 5, OPEN_HEX.row})
  testing.expect_value(t, state.fight.phase, Fight_Phase.Fighting)
  testing.expect_value(t, state.fight.turn, PLAYER)
  testing.expect_value(t, state.fight.points, ACTION_POINTS)
  far := fight_create(OPEN_HEX, {OPEN_HEX.column - SIGHT_RANGE - 4, OPEN_HEX.row})
  testing.expect_value(t, far.fight.phase, Fight_Phase.Quiet)
}

@(test)
each_action_costs_points :: proc(t: ^testing.T) {
  raider := Hex{OPEN_HEX.column - 6, OPEN_HEX.row}
  state := fight_create(OPEN_HEX, raider)
  orders := state.orders
  state_step(state, {order = order_of({OPEN_HEX.column - 2, OPEN_HEX.row})})
  wait_while_busy(state)
  testing.expect_value(t, state.fight.points, ACTION_POINTS - 2 * WALK_COST)
  testing.expect_value(t, state.actors[PLAYER].hex, Hex{OPEN_HEX.column - 2, OPEN_HEX.row})
  state_step(state, {pressed = {.Reload}})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Stand)
  state_step(state, {order = order_of(raider)})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Shoot)
  testing.expect_value(t, state.actors[PLAYER].shells, FULL_SHELLS - 1)
  testing.expect_value(t, state.fight.points, ACTION_POINTS - 2 * WALK_COST - SHOT_COST)
  wait_while_busy(state)
  testing.expect_value(t, state.fight.shots, 1)
  state_step(state, {order = order_of(raider)})
  testing.expect_value(t, state.fight.shots, 1)
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Stand)
  testing.expect_value(t, state.orders, orders)
}

@(test)
a_reload_fills_the_shotgun :: proc(t: ^testing.T) {
  state := fight_create(OPEN_HEX, {OPEN_HEX.column - 6, OPEN_HEX.row})
  state.actors[PLAYER].shells = 0
  testing.expect(t, !fight_can_shoot(state, PLAYER))
  state_step(state, {pressed = {.Reload}})
  testing.expect_value(t, state.fight.points, ACTION_POINTS - RELOAD_COST)
  wait_while_busy(state)
  testing.expect_value(t, state.actors[PLAYER].shells, FULL_SHELLS)
}

@(test)
orders_beyond_the_points_or_the_turn_do_nothing :: proc(t: ^testing.T) {
  state := fight_create(OPEN_HEX, {OPEN_HEX.column - 6, OPEN_HEX.row})
  far := order_of({OPEN_HEX.column, OPEN_HEX.row + ACTION_POINTS + 1})
  state_step(state, {order = far})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Stand)
  testing.expect_value(t, state.fight.points, ACTION_POINTS)
  state_step(state, {pressed = {.End_Turn}})
  testing.expect_value(t, state.fight.turn, Actor_Id.Raider)
  state_step(state, {order = order_of({OPEN_HEX.column + 1, OPEN_HEX.row})})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Stand)
  testing.expect(t, wait_for_player(state))
  testing.expect_value(t, state.fight.points, ACTION_POINTS)
}

@(test)
each_fighter_has_health :: proc(t: ^testing.T) {
  for id in FIGHTERS {
    testing.expectf(t, FULL_HEALTH[id] > 0, "%v has no health", id)
  }
}

@(test)
a_lost_fight_starts_again :: proc(t: ^testing.T) {
  raider := Hex{OPEN_HEX.column - 2, OPEN_HEX.row}
  state := fight_create(OPEN_HEX, raider)
  state.actors[PLAYER].health = 1
  state_step(state, {pressed = {.End_Turn}})
  for _ in 0 ..< 60 * shared.TICKS_PER_SECOND {
    if state.fight.phase == .Lost {
      break
    }
    state_step(state, {})
    if fight_may_act(state, PLAYER) {
      state_step(state, {pressed = {.End_Turn}})
    }
  }
  testing.expect_value(t, state.fight.phase, Fight_Phase.Lost)
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Down)
  for _ in 0 ..= LOST_TICKS {
    state_step(state, {})
  }
  testing.expect_value(t, state.fight.phase, Fight_Phase.Fighting)
  testing.expect_value(t, state.fight.losses, 1)
  for id in FIGHTERS {
    testing.expect_value(t, state.actors[id].health, FULL_HEALTH[id])
    testing.expect_value(t, state.actors[id].shells, FULL_SHELLS)
    testing.expect_value(t, state.actors[id].activity, Activity.Stand)
  }
  testing.expect_value(t, state.actors[PLAYER].hex, OPEN_HEX)
  testing.expect_value(t, state.actors[.Raider].hex, raider)
}

@(test)
a_beaten_raider_stays_down :: proc(t: ^testing.T) {
  raider := Hex{OPEN_HEX.column - 2, OPEN_HEX.row}
  state := fight_create(OPEN_HEX, raider)
  for _ in 0 ..< 20 {
    if state.fight.phase != .Fighting {
      break
    }
    state.actors[.Raider].health = 1
    state.actors[PLAYER].health = FULL_HEALTH[PLAYER]
    state.actors[PLAYER].shells = FULL_SHELLS
    testing.expect(t, wait_for_player(state))
    state_step(state, {order = order_of(state.actors[.Raider].hex)})
    wait_while_busy(state)
    state_step(state, {pressed = {.End_Turn}})
  }
  testing.expect_value(t, state.fight.phase, Fight_Phase.Quiet)
  testing.expect_value(t, state.fight.wins, 1)
  for _ in 0 ..< 60 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect_value(t, state.fight.phase, Fight_Phase.Quiet)
  testing.expect_value(t, state.actors[.Raider].activity, Activity.Down)
  testing.expect(t, actor_send(state, PLAYER, state.actors[.Raider].hex, nil))
}

@(test)
the_raider_comes_only_when_it_is_on :: proc(t: ^testing.T) {
  latest := (RAIDER_FIRST_SECONDS + RAIDER_JITTER_SECONDS + 1) * shared.TICKS_PER_SECOND
  state := new(State, context.temp_allocator)
  state_init(state, 1)
  for _ in 0 ..< latest {
    state_step(state, {})
  }
  testing.expect(t, state.actors[.Raider].activity != .Away)
  fight_switch(state)
  testing.expect_value(t, state.fight.phase, Fight_Phase.Quiet)
  pinned := new(State, context.temp_allocator)
  state_init(pinned, PINNED_SEEDS)
  for current in ([?]^State{state, pinned}) {
    for _ in 0 ..< latest {
      state_step(current, {})
    }
    testing.expect_value(t, current.actors[.Raider].activity, Activity.Away)
  }
  fight_switch(state)
  for _ in 0 ..< (RAIDER_AGAIN_SECONDS + 1) * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect(t, state.actors[.Raider].activity != .Away)
}

@(test)
people_hide_from_a_fight :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 1)
  for _ in 0 ..< shared.BOT_LIMIT_TICKS {
    state_step(state, {})
    if state.fight.phase == .Fighting {
      break
    }
  }
  testing.expect_value(t, state.fight.phase, Fight_Phase.Fighting)
  for _ in 0 ..< 10 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  for id in ([?]Actor_Id{.Tinker, .Keeper}) {
    testing.expect(t, id in state.fight.hidden)
    for fighter in FIGHTERS {
      sight := sight_between(state.actors[fighter].hex, state.actors[id].hex)
      testing.expectf(t, !sight.clear, "%v sees %v", fighter, id)
    }
  }
}

@(test)
a_fight_does_not_bring_back_who_has_left :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 1)
  state.fight.on = false
  time_set(state, 22 * HOUR_TICKS)
  gone := bit_set[Actor_Id;u16]{.Peddler, .Cart}
  for _ in 0 ..< 3 * HOUR_TICKS {
    if state.actors[.Peddler].activity == .Away {
      break
    }
    state_step(state, {})
  }
  for id in gone {
    testing.expect_value(t, state.actors[id].activity, Activity.Away)
  }
  state.actors[PLAYER].hex = OPEN_HEX
  state.actors[PLAYER].health = 1
  state.actors[.Raider].hex = {OPEN_HEX.column - 2, OPEN_HEX.row}
  set_activity(&state.actors[.Raider], .Stand)
  for _ in 0 ..< 120 * shared.TICKS_PER_SECOND {
    input: shared.Input
    if fight_may_act(state, PLAYER) {
      input.pressed = {.End_Turn}
    }
    state_step(state, input)
    for id in gone {
      if !testing.expect_value(t, state.actors[id].activity, Activity.Away) {
        return
      }
    }
    if state.fight.losses > 0 && state.fight.phase == .Fighting {
      break
    }
  }
  testing.expect_value(t, state.fight.losses, 1)
  testing.expect_value(t, state.fight.phase, Fight_Phase.Fighting)
  testing.expect(t, state_is_valid(state))
}

@(test)
each_entry_is_open_and_leads_to_the_camp :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 1)
  for hex in LEVEL_ENTRIES {
    path: Path
    testing.expect(t, level_is_open(hex))
    testing.expect(t, path_find(state, hex, LEVEL_BEHIND, .Raider, &path))
  }
}

@(private = "file")
expect_true_offers :: proc(t: ^testing.T, state: ^State) -> (refusals: bit_set[Refusal]) {
  copy := new(State, context.temp_allocator)
  for index in 0 ..< COLUMNS * ROWS {
    hex := hex_at(index)
    offer := fight_offer(state, hex)
    refusals += {offer.refusal}
    copy^ = state^
    fight_order(copy, hex, false)
    accepted := copy.changes != state.changes
    if !testing.expectf(t, accepted == (offer.refusal == .None), "%v: %v", hex, offer) {
      return
    }
  }
  return refusals
}

@(test)
an_offer_tells_exactly_what_a_click_does :: proc(t: ^testing.T) {
  state := fight_create(OPEN_HEX, {OPEN_HEX.column - 5, OPEN_HEX.row})
  testing.expect(t, wait_for_player(state))
  seen := expect_true_offers(t, state)
  state.fight.points = SHOT_COST - 1
  seen += expect_true_offers(t, state)
  state.fight.points = ACTION_POINTS
  state.actors[PLAYER].shells = 0
  seen += expect_true_offers(t, state)
  state.actors[PLAYER].shells = FULL_SHELLS
  state.actors[PLAYER].hex = {19, 59}
  state.actors[.Raider].hex = {21, 59}
  seen += expect_true_offers(t, state)
  state.fight.turn = .Raider
  seen += expect_true_offers(t, state)
  testing.expect_value(t, card(seen), len(Refusal))
}

@(test)
a_run_costs_the_points_of_a_walk :: proc(t: ^testing.T) {
  goal := Hex{OPEN_HEX.column - 2, OPEN_HEX.row}
  state := fight_create(OPEN_HEX, {OPEN_HEX.column - 6, OPEN_HEX.row})
  state_step(state, {order = order_of(goal, runs = true)})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Run)
  wait_while_busy(state)
  testing.expect_value(t, state.fight.points, ACTION_POINTS - 2 * WALK_COST)
  testing.expect_value(t, state.actors[PLAYER].hex, goal)
}

#+build !js
#+build !freestanding
package game

import "core:math"
import "core:math/linalg"
import "core:testing"

import "../shared"

@(private = "file")
play :: proc(state: ^State, seed: u64) -> bool {
  state_init(state, seed)
  for _ in 0 ..< shared.BOT_LIMIT_TICKS {
    if bot_finished(state) {
      return true
    }
    state_step(state, bot_input(state))
    if !state_is_valid(state) {
      return false
    }
  }
  return false
}

@(private = "file")
expect_near :: proc(t: ^testing.T, a, b: [2]f32, loc := #caller_location) {
  testing.expectf(
    t,
    abs(a.x - b.x) < 0.0001 && abs(a.y - b.y) < 0.0001,
    "%v is not %v",
    a,
    b,
    loc = loc,
  )
}

@(test)
the_bot_uses_each_place_and_finishes :: proc(t: ^testing.T) {
  for seed in u64(1) ..= 5 {
    state: State
    testing.expect(t, play(&state, seed))
    for spot in ([?]Spot_Kind{.Pump, .Lamp, .Brazier, .Bench, .Radio}) {
      testing.expectf(t, state.uses[spot] > 0, "seed %d: %v has no use", seed, spot)
    }
    again: State
    testing.expect(t, play(&again, seed))
    testing.expect_value(t, state_hash(&state), state_hash(&again))
  }
}

@(test)
each_direction_moves_one_hexagon :: proc(t: ^testing.T) {
  for hex in ([?]Hex{{20, 44}, {20, 45}}) {
    for direction in Direction {
      next := hex_next(hex, direction)
      expect_near(t, hex_place(hex) + direction_step(direction), hex_place(next))
      testing.expect_value(t, hex_distance(hex, next), 1)
      testing.expect_value(t, direction_towards(hex, next), direction)
      testing.expect_value(t, hex_from_place(hex_place(next)), next)
    }
  }
}

@(test)
an_order_keeps_its_hexagon :: proc(t: ^testing.T) {
  for index in 0 ..< COLUMNS * ROWS {
    hex, ok := order_hex(order_of(hex_at(index)))
    testing.expect(t, ok && hex == hex_at(index))
    running := order_of(hex_at(index), runs = true)
    hex, ok = order_hex(running)
    testing.expect(t, ok && hex == hex_at(index))
    testing.expect(t, order_runs(running) && !order_runs(order_of(hex_at(index))))
    _, ok = order_row(running)
    testing.expect(t, !ok)
  }
  _, ok := order_hex(shared.NO_ORDER)
  testing.expect(t, !ok)
  testing.expect_value(t, order_of({-1, 4}), shared.NO_ORDER)
  testing.expect_value(t, order_of({-1, 4}, runs = true), shared.NO_ORDER)
}

@(test)
a_walk_and_a_run_have_whole_steps_at_each_rate :: proc(t: ^testing.T) {
  for runs in ([?]bool{false, true}) {
    for rate in shared.Rate_Choice {
      state := new(State)
      defer free(state)
      state_init(state, 1)
      state.rate = rate
      actor := &state.actors[PLAYER]
      start := actor.hex
      direction := Direction.East
      for candidate in Direction {
        if level_is_open(hex_next(hex_next(start, candidate), candidate)) {
          direction = candidate
        }
      }
      goal := hex_next(hex_next(start, direction), direction)
      testing.expect(t, actor_send(state, PLAYER, goal, nil, runs = runs))
      steps := 0
      for (actor.activity in MOVING) && steps < 100 {
        before := actor_place(actor)
        people_walk(state, UNITS_PER_SECOND / shared.RATES[rate])
        moved := actor_place(actor) - before
        testing.expect(t, moved != {})
        if actor.activity in MOVING {
          testing.expect_value(t, actor.activity, Activity.Run if runs else .Walk)
        }
        steps += 1
      }
      testing.expect_value(t, actor.hex, goal)
      whole := WALK_UNITS * shared.RATES[rate] / UNITS_PER_SECOND
      testing.expect_value(t, steps, whole / RUN_PACE if runs else whole)
    }
  }
}

@(test)
each_place_can_be_reached :: proc(t: ^testing.T) {
  for spot, kind in LEVEL_SPOTS {
    testing.expectf(t, level_is_open(spot.hex), "%v has a closed hexagon", kind)
    testing.expectf(t, !level_is_open(spot.at), "%v is open ground", kind)
    found, ok := level_spot(spot.at)
    testing.expectf(t, ok && found == kind, "%v answers as %v", kind, found)
  }
  testing.expect(t, level_is_indoor(LEVEL_SPOTS[.Lamp].hex))
  testing.expect(t, level_is_open(LEVEL_BEHIND) && !level_is_indoor(LEVEL_BEHIND))
}

@(test)
the_shop_opens_only_at_its_door :: proc(t: ^testing.T) {
  door: Maybe(Hex)
  for index in 0 ..< COLUMNS * ROWS {
    hex := hex_at(index)
    if !level_is_indoor(hex) {
      continue
    }
    for direction in Direction {
      next := hex_next(hex, direction)
      if !level_is_open(next) || level_is_indoor(next) {
        continue
      }
      first := door.? or_else next
      door = first
      testing.expectf(t, hex_distance(first, next) <= 1, "%v to %v goes through a wall", hex, next)
    }
  }
  testing.expect(t, door != nil, "The shop has no door")
}

@(test)
the_roof_opens_only_inside :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  testing.expect(t, !roof_is_open(state))
  state.actors[PLAYER].hex = LEVEL_SPOTS[.Lamp].hex
  testing.expect(t, roof_is_open(state))
}

@(test)
a_new_time_of_day_is_saved :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  testing.expect_value(t, time_mood(state), shared.Mood.Day)
  testing.expect_value(t, time_of_day(state), START_HOUR * HOUR_TICKS)
  state_step(state, {pressed = {.Time}})
  testing.expect_value(t, time_of_day(state), (START_HOUR + 1) * HOUR_TICKS + 1)
  testing.expect_value(t, state.save_revision, 1)
  seen: bit_set[shared.Mood]
  for _ in 0 ..< DAY_HOURS - 1 {
    state_step(state, {pressed = {.Time}})
    seen += {time_mood(state)}
  }
  testing.expect_value(t, seen, ~bit_set[shared.Mood]{})
  testing.expect_value(t, time_of_day(state), START_HOUR * HOUR_TICKS + DAY_HOURS)
  loaded := new(State)
  defer free(loaded)
  data: [size_of(Save)]u8
  save_write(state, data[:])
  state_init(loaded, 2)
  loaded.tick = 3 * DAY_TICKS + 7
  testing.expect(t, save_read(loaded, SAVE_VERSION, data[:]))
  testing.expect(t, abs(time_of_day(loaded) - time_of_day(state)) <= 1)
}

@(test)
time_passes_and_each_hour_is_saved :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  for _ in 0 ..< 2 * HOUR_TICKS {
    state_step(state, {})
  }
  testing.expect_value(t, time_of_day(state), (START_HOUR + 2) * HOUR_TICKS)
  testing.expect_value(t, state.save_revision, 2)
  testing.expect_value(t, state.save.clock, u64(time_of_day(state)))
  state_init(state, PINNED_SEEDS)
  for _ in 0 ..< 2 * HOUR_TICKS {
    state_step(state, {})
  }
  testing.expect_value(t, time_of_day(state), MOOD_HOURS[.Day] * HOUR_TICKS)
  testing.expect_value(t, state.save_revision, 0)
}

@(test)
a_pinned_seed_sets_the_look :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(
    state,
    PINNED_SEEDS + 2 + len(shared.Mood) * (1 + 3 * (3 + 4 * (1 + 3 * (0b0010 + 16 * 4)))),
  )
  testing.expect_value(t, time_mood(state), shared.Mood.Night)
  testing.expect_value(t, state.palette, shared.Palette_Choice.Small)
  testing.expect_value(t, state.rate, shared.Rate_Choice.Rate_30)
  testing.expect_value(t, state.resolution, shared.Resolution.Fine)
  testing.expect_value(t, state.features, shared.ALL_FEATURES - {.Occlusion})
  testing.expect_value(t, state.exhibit, Exhibit.Drifter_Use)
}

@(test)
a_person_leaves_a_place_that_the_player_wants :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  keeper := &state.actors[.Keeper]
  keeper.hex = LEVEL_SPOTS[.Pump].hex
  state_step(state, {order = order_of(LEVEL_SPOTS[.Pump].at)})
  testing.expect_value(t, state.actors[PLAYER].activity, Activity.Walk)
  testing.expect_value(t, state.orders, 0)
  for _ in 0 ..< 2 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect(t, keeper.hex != LEVEL_SPOTS[.Pump].hex)
}

@(test)
free_camera_turns_and_returns :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  center := state.camera.value
  state_step(state, {pressed = {.Turn}})
  testing.expect(t, state.turning)
  for _ in 0 ..< 400 {
    state_step(state, {move = {1, -1}, zoom = 1})
    testing.expect(t, abs(state.turn.yaw) <= math.PI + TURN_SPEED)
    step := state.turn.yaw - state.turn_previous.yaw
    testing.expect(t, abs(step) < 2 * TURN_SPEED, "The turn must not jump")
  }
  testing.expect_value(t, state.turn.tilt, f32(TILT_HIGH))
  testing.expect_value(t, state.turn.zoom, ZOOM_LIMIT[1])
  testing.expect_value(t, state.camera.value, center)
  state_step(state, {pressed = {.Center}})
  testing.expect(t, state.spinning)
  state_step(state, {pressed = {.Center}})
  testing.expect(t, state.flying && !state.spinning)
  state_step(state, {move = {1, 0}})
  testing.expect(t, !state.spinning && !state.flying)
  state_step(state, {pressed = {.Turn}})
  for _ in 0 ..< 4 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect_value(t, state.flight, 0)
  testing.expect_value(t, turn_between(state, 0.5), shared.Turn{})
}

@(test)
the_turn_button_starts_the_free_camera :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  state_step(state, {turn = {2, 0}})
  testing.expect(t, state.turning)
  testing.expect(t, state.turn.yaw > 0)
}

@(test)
the_edge_pans_to_the_limit_and_an_order_brings_the_view_back :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  start := state.camera.value
  state.panel = true
  state_step(state, {pan = {1, 0}})
  testing.expect(t, state.camera.value.x > start.x, "The panel must not stop the edge")
  state.panel = false
  for _ in 0 ..< 10 * shared.TICKS_PER_SECOND {
    state_step(state, {pan = {1, 0}})
  }
  testing.expect_value(t, state.camera.value, [2]f32{CAMERA_LIMIT.x, start.y})
  testing.expect(t, !state.camera.follows)
  state_step(state, {pressed = {.Center}})
  testing.expect(t, state.camera.follows)
  testing.expect(t, state.camera.value.x < CAMERA_LIMIT.x)
}

@(test)
a_drag_moves_the_view_at_once_and_ends_the_following :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  start := state.camera.value
  drag := [2]f32{0.5, -0.25}
  wanted := start + drag * {1, 1 / shared.PITCH_SINE}
  testing.expect_value(t, camera_between(state, 0.5, drag), wanted)
  state_step(state, {drag = drag})
  for fraction in ([?]f32{0, 0.5, 1}) {
    testing.expect(t, linalg.distance(camera_between(state, fraction, {}), wanted) < 0.0001)
  }
  testing.expect(t, !state.camera.follows)
  state_step(state, {drag = {1000, 0}})
  testing.expect_value(t, camera_between(state, 1, {5, 0}).x, CAMERA_LIMIT.x)
  state.camera.follows = true
  state.panel = true
  center := state.camera.value
  state_step(state, {drag = {-1, 0}})
  testing.expect(t, state.camera.follows)
  testing.expect(t, camera_between(state, 1, {-1, 0}).x >= state.camera.value.x)
  testing.expect(t, state.camera.value.x <= center.x)
}

@(test)
the_edge_does_not_move_the_free_camera :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  state_step(state, {pressed = {.Turn}})
  center, turn := state.camera.value, state.turn
  state_step(state, {pan = {1, 1}})
  testing.expect_value(t, state.camera.value, center)
  testing.expect_value(t, state.turn, turn)
}

@(test)
a_new_order_changes_a_walk_to_a_run_without_a_jump :: proc(t: ^testing.T) {
  state := new(State, context.temp_allocator)
  state_init(state, 3)
  actor := &state.actors[PLAYER]
  goal := order_of(LEVEL_SPOTS[.Pump].at)
  runs := false
  state_step(state, {order = goal})
  testing.expect_value(t, actor.activity, Activity.Walk)
  for tick in 1 ..= 60 {
    order := shared.NO_ORDER
    if tick % 10 == 0 {
      runs = !runs
      order = order_of(LEVEL_SPOTS[.Pump].at, runs)
    }
    before := actor_place(actor)
    state_step(state, {order = order})
    moved := linalg.length(actor_place(actor) - before)
    units := UNITS_PER_SECOND / shared.RATES[state.rate] * (RUN_PACE if runs else 1)
    longest := f32(units) / UNITS_PER_HEX
    testing.expectf(t, moved <= longest + 0.001, "tick %d: %f", tick, moved)
    testing.expect_value(t, actor.activity, Activity.Run if runs else .Walk)
    testing.expect(t, state_is_valid(state))
  }
}

@(test)
a_run_ends_with_the_use_of_a_place :: proc(t: ^testing.T) {
  ticks: [2]int
  for &count, index in ticks {
    state := new(State, context.temp_allocator)
    state_init(state, 3)
    state_step(state, {order = order_of(LEVEL_SPOTS[.Pump].at, runs = index == 1)})
    for state.uses[.Pump] == 0 && count < 60 * shared.TICKS_PER_SECOND {
      state_step(state, {})
      count += 1
    }
    testing.expect_value(t, state.uses[.Pump], 1)
  }
  testing.expectf(t, ticks[1] < ticks[0] * 7 / 10, "%v ticks", ticks)
}

@(test)
an_order_selects_the_time_of_day :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  for minute in ([?]int{0, 7 * HOUR_MINUTES + 30, DAY_MINUTES - 1}) {
    order := order_of_time(minute)
    _, is_hex := order_hex(order)
    _, is_row := order_row(order)
    testing.expect(t, !is_hex && !is_row)
    state_step(state, {order = order})
    testing.expect_value(t, time_of_day(state), minute * HOUR_TICKS / HOUR_MINUTES)
  }
  revision := state.save_revision
  state_step(state, {order = order_of_time(DAY_MINUTES - 2)})
  testing.expect_value(t, state.save_revision, revision)
  for _ in 0 ..< 3 {
    state_step(state, {order = order_of_time(12 * HOUR_MINUTES)})
  }
  testing.expect_value(t, state.save_revision, revision + 1)
  for row in Row {
    _, is_time := order_time(order_of_row(row))
    testing.expect(t, !is_time)
  }
}

@(test)
the_player_can_walk_to_the_hand_in_the_north :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  testing.expect(t, level_is_tall(LEVEL_HAND))
  start := LEVEL_STARTS[PLAYER].hex
  near := Hex{LEVEL_HAND.column, LEVEL_HAND.row + 4}
  testing.expect(t, level_is_open(near))
  path: Path
  testing.expect(t, path_find(state, start, near, PLAYER, &path))
  camera_show(state, hex_place(LEVEL_HAND))
  testing.expect_value(t, state.camera.value, hex_place(LEVEL_HAND))
}

@(test)
the_player_can_walk_to_the_car_on_the_highway_and_cross_it :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  path: Path
  testing.expect(t, path_find(state, LEVEL_STARTS[PLAYER].hex, LEVEL_HIGHWAY, PLAYER, &path))
  car := hex_from_place(hex_place(LEVEL_HIGHWAY) - {1.1, 1.905})
  testing.expect(t, level_is_tall(car), "The car must stop shots")
  south := hex_from_place(hex_place(LEVEL_HIGHWAY) + {4, 10})
  testing.expect(t, level_is_open(south))
  testing.expect(t, path_find(state, LEVEL_HIGHWAY, south, PLAYER, &path))
}

@(test)
the_player_can_follow_the_road_to_the_bunker :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  path: Path
  testing.expect(t, path_find(state, LEVEL_STARTS[PLAYER].hex, LEVEL_BUNKER, PLAYER, &path))
  behind := hex_from_place(hex_place(LEVEL_BUNKER) + {1.9, -1.1})
  testing.expect(t, level_is_tall(behind), "The door must be closed")
  testing.expect(t, hex_place(LEVEL_BUNKER).x < CAMERA_LIMIT.x + VIEW_REACH.x)
}

@(test)
the_door_starts_an_alarm_that_ends_and_can_start_again :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 1)
  state.fight.on = false
  for round in 1 ..= 2 {
    state_step(state, {order = order_of(LEVEL_SPOTS[.Door].at, runs = true)})
    for _ in 0 ..< 90 * shared.TICKS_PER_SECOND {
      if state.uses[.Door] == round {
        break
      }
      state_step(state, {})
    }
    testing.expect_value(t, state.uses[.Door], round)
    until := state.alarm_until
    spot_use(state, .Door)
    testing.expect_value(t, state.alarm_until, until)
    state.uses[.Door] = round
    last := -1
    for {
      age, on := alarm_age(state)
      if !on {
        break
      }
      testing.expect_value(t, age, last + 1)
      last = age
      state_step(state, {})
    }
    testing.expect_value(t, last, ALARM_TICKS - 1)
    testing.expect(t, state_is_valid(state))
  }
}

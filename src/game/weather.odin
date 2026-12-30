package game

import "../shared"

@(private = "file")
RANDOM_SALT :: 0x3c6ef372
@(private = "file")
FIRST_SECONDS :: [2]int{30, 60}
@(private = "file")
STAY_SECONDS :: [2]int{50, 120}
@(private = "file")
CLOUD_SECONDS :: 12
@(private = "file")
RAIN_SECONDS :: 8
@(private = "file")
WIND_SECONDS :: 6
@(private = "file")
SOAK_SECONDS :: 25
@(private = "file")
DRY_SECONDS :: 90
@(private = "file")
RAIN_CLOUDS :: 0.9
@(private = "file")
STRIKE_RAIN :: 0.7
@(private = "file")
STRIKE_SECONDS :: [2]int{STRIKE_LEAST_SECONDS, 18}
STRIKE_LEAST_SECONDS :: 6
PINNED_STRIKE_SECONDS :: 2

Weather_Values :: struct {
  clouds: f32,
  rain:   f32,
  wind:   f32,
}

Strike :: struct {
  tick: u64,
  away: f32,
  side: f32,
}

Sky :: struct {
  choice:    shared.Weather_Choice,
  kind:      shared.Weather,
  random:    Random,
  change_at: u64,
  using now: Weather_Values,
  wetness:   f32,
  strike_at: u64,
  strikes:   int,
  strike:    Strike,
}

@(rodata)
WEATHERS := [shared.Weather]Weather_Values {
  .Clear = {},
  .Overcast = {clouds = 0.75, wind = 0.35},
  .Rain = {clouds = 1, rain = 0.5, wind = 0.55},
  .Storm = {clouds = 1, rain = 1, wind = 1},
}

@(rodata)
HELD_WEATHERS := [shared.Weather_Choice]Maybe(shared.Weather) {
  .Automatic = nil,
  .Clear     = .Clear,
  .Overcast  = .Overcast,
  .Rain      = .Rain,
  .Storm     = .Storm,
}

@(private)
weather_init :: proc(state: ^State) {
  sky := &state.sky
  sky.random.state = state.seed ~ RANDOM_SALT
  sky.change_at = state.tick + stay_ticks(sky, FIRST_SECONDS)
  weather_settle(state)
  if state.pinned && sky.rain >= STRIKE_RAIN {
    sky.strike_at = state.tick + PINNED_STRIKE_SECONDS * shared.TICKS_PER_SECOND
  }
}

@(private)
weather_settle :: proc(state: ^State) {
  sky := &state.sky
  if held, ok := HELD_WEATHERS[sky.choice].?; ok {
    sky.kind = held
  }
  sky.now = WEATHERS[sky.kind]
  sky.wetness = 1 if sky.rain > 0 else 0
}

@(private)
weather_choose :: proc(state: ^State, choice: shared.Weather_Choice) {
  sky := &state.sky
  sky.choice = choice
  if held, ok := HELD_WEATHERS[choice].?; ok {
    sky.kind = held
  } else {
    sky.change_at = state.tick + stay_ticks(sky, STAY_SECONDS)
  }
}

@(private)
weather_held :: proc(kind: shared.Weather) -> shared.Weather_Choice {
  for held, choice in HELD_WEATHERS {
    if held == kind {
      return choice
    }
  }
  return .Automatic
}

weather_forecast :: proc(state: ^State) -> shared.Weather {
  if state.online.role == .Client {
    return state.online.next
  }
  sky := state.sky
  return weather_next(&sky)
}

@(private)
weather_step :: proc(state: ^State) {
  sky := &state.sky
  if sky.choice == .Automatic && state.tick >= sky.change_at {
    sky.kind = weather_next(sky)
    sky.change_at = state.tick + stay_ticks(sky, STAY_SECONDS)
  }
  weather_change(sky)
  strikes_step(state)
}

@(private)
weather_change :: proc(sky: ^Sky) {
  wanted := WEATHERS[sky.kind]
  if sky.clouds < RAIN_CLOUDS {
    wanted.rain = 0
  }
  if sky.rain > 0 {
    wanted.clouds = max(wanted.clouds, RAIN_CLOUDS)
  }
  sky.clouds = approach(sky.clouds, wanted.clouds, CLOUD_SECONDS)
  sky.rain = approach(sky.rain, wanted.rain, RAIN_SECONDS)
  sky.wind = approach(sky.wind, wanted.wind, WIND_SECONDS)
  if sky.rain > 0 {
    sky.wetness = min(sky.wetness + sky.rain * shared.TICK_SECONDS / SOAK_SECONDS, 1)
  } else {
    sky.wetness = approach(sky.wetness, 0, DRY_SECONDS)
  }
}

@(private = "file")
strikes_step :: proc(state: ^State) {
  sky := &state.sky
  if sky.rain < STRIKE_RAIN {
    sky.strike_at = 0
    return
  }
  if sky.strike_at == 0 {
    sky.strike_at = state.tick + stay_ticks(sky, STRIKE_SECONDS)
  }
  if state.tick >= sky.strike_at {
    sky.strikes += 1
    sky.strike.tick = state.tick
    sky.strike.away = f32(random_below(&sky.random, 101)) / 100
    sky.strike.side = f32(random_below(&sky.random, 201)) / 100 - 1
    sky.strike_at = state.tick + stay_ticks(sky, STRIKE_SECONDS)
  }
}

@(private = "file")
weather_next :: proc(sky: ^Sky) -> shared.Weather {
  chance := random_below(&sky.random, 100)
  switch sky.kind {
  case .Clear:
    return .Overcast
  case .Overcast:
    return .Clear if chance < 35 else .Rain
  case .Rain:
    return .Overcast if chance < 45 else .Storm
  case .Storm:
    return .Rain
  }
  return .Clear
}

@(private = "file")
stay_ticks :: proc(sky: ^Sky, seconds: [2]int) -> u64 {
  most := (seconds[1] - seconds[0]) * shared.TICKS_PER_SECOND
  return u64(seconds[0] * shared.TICKS_PER_SECOND + random_below(&sky.random, most))
}

@(private = "file")
approach :: proc(value, wanted, seconds: f32) -> f32 {
  step := shared.TICK_SECONDS / seconds
  return value + clamp(wanted - value, -step, step)
}

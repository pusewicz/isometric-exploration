package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private)
Daylight :: struct {
  sun:          [3]f32,
  sun_color:    [3]f32,
  ambient_up:   [3]f32,
  ambient_down: [3]f32,
  lamps:        f32,
  shadow:       f32,
  haze:         [3]f32,
  lit:          f32,
  mist:         f32,
  fireflies:    f32,
  lamp_shadows: bool,
}

@(private = "file", rodata)
MOOD_LIGHTS := [shared.Mood]Daylight {
  .Day = {
    sun_color = {1.42, 1.30, 1.08},
    ambient_up = {0.33, 0.37, 0.48},
    ambient_down = {0.27, 0.23, 0.26},
    lamps = 0.35,
    shadow = 0.48,
    haze = {0.64, 0.66, 0.69},
  },
  .Dusk = {
    sun_color = {2.30, 1.24, 0.62},
    ambient_up = {0.24, 0.23, 0.33},
    ambient_down = {0.19, 0.14, 0.15},
    lamps = 0.9,
    shadow = 0.40,
    haze = {0.50, 0.33, 0.34},
    lit = 1,
  },
  .Night = {
    ambient_up = {0.10, 0.12, 0.18},
    ambient_down = {0.07, 0.07, 0.09},
    lamps = 1.25,
    shadow = 0.35,
    haze = {0.11, 0.13, 0.21},
    lit = 1,
    fireflies = 1,
  },
  .Morning = {
    sun_color = {2.05, 1.50, 1.02},
    ambient_up = {0.31, 0.35, 0.45},
    ambient_down = {0.23, 0.22, 0.27},
    lamps = 0.6,
    shadow = 0.44,
    haze = {0.70, 0.67, 0.66},
    lit = 1,
    mist = 1,
  },
}

@(private = "file")
NIGHT_HEIGHT :: -0.20
@(private = "file")
LOW_HEIGHT :: 0.18
@(private = "file")
DAY_HEIGHT :: 0.50
@(private = "file")
LEAST_HEIGHT :: 0.05
@(private = "file")
SUN_EDGES :: [2]f32{0.01, 0.20}
@(private = "file")
SUN_RED :: [3]f32{1, 0.60, 0.36}
@(private = "file")
MOON_EDGES :: [2]f32{0.02, 0.22}
@(private = "file")
MOON_DARK_EDGES :: [2]f32{-0.20, -0.03}
@(private = "file")
MOON_COLOR :: [3]f32{0.34, 0.44, 0.66}
@(private = "file")
SIDE_EDGES :: [2]f32{-0.35, 0.35}
@(private = "file")
LANTERN_EDGES :: [2]f32{0.4, 0.8}
@(private = "file")
MIST_EDGES :: [2]f32{0.4, 1}
@(private = "file")
FIREFLY_EDGES :: [2]f32{0.4, 1}

@(private)
daylight_at :: proc(rules: ^game.State) -> Daylight {
  return daylight_of(game.moment_now(rules))
}

@(private)
time_control :: proc(c: ^Context, rules: ^game.State) {
  hour := f32(game.time_of_day(rules)) / game.HOUR_TICKS
  if chosen, moved := time_slider(c, rules, "Hour of the day", hour, game.DAY_HOURS); moved {
    c.frame.order = game.order_of_time(int(math.round(chosen * game.HOUR_MINUTES)))
  }
  day := f32(min(game.day_now(rules), game.YEAR_DAYS))
  if chosen, moved := time_slider(c, rules, "Days since the start", day, game.YEAR_DAYS); moved {
    c.frame.order = game.order_of_day(int(math.round(chosen)))
  }
}

@(private = "file")
time_slider :: proc(
  c: ^Context,
  rules: ^game.State,
  name: string,
  value, most: f32,
) -> (
  chosen: f32,
  moved: bool,
) {
  group := "Time"
  key := shared.knob_key(group, name)
  chosen, moved = shared.tweaks_find(c.tweaks, key)
  if moved {
    shared.tweaks_remove(c.tweaks, key)
  }
  if rules.online.role != .Alone {
    return 0, false
  }
  knob(c, group, name, chosen if moved else value, 0, most)
  return chosen, moved
}

@(private)
daylight_of :: proc(moment: int) -> (day: Daylight) {
  sun, moon := game.sun_way(moment), game.moon_way(moment)
  morning := math.smoothstep(SIDE_EDGES[0], SIDE_EDGES[1], sun.x)
  low := daylight_mix(&MOOD_LIGHTS[.Dusk], &MOOD_LIGHTS[.Morning], morning)
  if sun.y < LOW_HEIGHT {
    part := clamp((sun.y - NIGHT_HEIGHT) / (LOW_HEIGHT - NIGHT_HEIGHT), 0, 1)
    day = daylight_mix(&MOOD_LIGHTS[.Night], &low, part)
    day.sun_color = low.sun_color
  } else {
    part := clamp((sun.y - LOW_HEIGHT) / (DAY_HEIGHT - LOW_HEIGHT), 0, 1)
    day = daylight_mix(&low, &MOOD_LIGHTS[.Day], part)
  }
  day.lit = math.smoothstep(LANTERN_EDGES[0], LANTERN_EDGES[1], day.lit)
  day.mist = math.smoothstep(MIST_EDGES[0], MIST_EDGES[1], day.mist)
  day.fireflies = math.smoothstep(FIREFLY_EDGES[0], FIREFLY_EDGES[1], day.fireflies)
  day.lamp_shadows = sun.y < SUN_EDGES[0] || (sun.x < 0 && sun.y < DAY_HEIGHT)
  power := math.smoothstep(SUN_EDGES[0], SUN_EDGES[1], sun.y)
  if power > 0 {
    day.sun = sun
    day.sun_color *= linalg.lerp(SUN_RED, [3]f32{1, 1, 1}, power) * power
  } else {
    power = moon_power(moment, sun.y, moon.y)
    day.sun = moon
    day.sun_color = MOON_COLOR * power
  }
  day.sun.y = max(day.sun.y, LEAST_HEIGHT)
  day.shadow *= power
  return day
}

@(private = "file")
moon_power :: proc(moment: int, sun_height, moon_height: f32) -> f32 {
  full := game.moon_fullness(moment)
  risen := math.smoothstep(MOON_EDGES[0], MOON_EDGES[1], moon_height)
  dark := 1 - math.smoothstep(MOON_DARK_EDGES[0], MOON_DARK_EDGES[1], sun_height)
  return full * math.sqrt(full) * risen * dark
}

@(private = "file")
daylight_mix :: proc(a, b: ^Daylight, part: f32) -> Daylight {
  return {
    sun_color = linalg.lerp(a.sun_color, b.sun_color, part),
    ambient_up = linalg.lerp(a.ambient_up, b.ambient_up, part),
    ambient_down = linalg.lerp(a.ambient_down, b.ambient_down, part),
    lamps = math.lerp(a.lamps, b.lamps, part),
    shadow = math.lerp(a.shadow, b.shadow, part),
    haze = linalg.lerp(a.haze, b.haze, part),
    lit = math.lerp(a.lit, b.lit, part),
    mist = math.lerp(a.mist, b.mist, part),
    fireflies = math.lerp(a.fireflies, b.fireflies, part),
  }
}

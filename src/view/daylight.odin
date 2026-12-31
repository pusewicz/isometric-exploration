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
    sun = {-0.72, 1.40, 0.30},
    sun_color = {1.42, 1.30, 1.08},
    ambient_up = {0.33, 0.37, 0.48},
    ambient_down = {0.27, 0.23, 0.26},
    lamps = 0.35,
    shadow = 0.48,
    haze = {0.64, 0.66, 0.69},
  },
  .Dusk = {
    sun = {-0.86, 0.50, 0.34},
    sun_color = {1.45, 0.74, 0.36},
    ambient_up = {0.24, 0.23, 0.33},
    ambient_down = {0.19, 0.14, 0.15},
    lamps = 0.9,
    shadow = 0.40,
    haze = {0.50, 0.33, 0.34},
    lit = 1,
    lamp_shadows = true,
  },
  .Night = {
    sun = {-0.45, 1.0, 0.30},
    sun_color = {0.19, 0.24, 0.36},
    ambient_up = {0.10, 0.12, 0.18},
    ambient_down = {0.07, 0.07, 0.09},
    lamps = 1.25,
    shadow = 0.35,
    haze = {0.11, 0.13, 0.21},
    lit = 1,
    fireflies = 1,
    lamp_shadows = true,
  },
  .Morning = {
    sun = {0.92, 0.62, 0.34},
    sun_color = {1.30, 0.96, 0.66},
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
Light_Point :: struct {
  hour: f32,
  mood: shared.Mood,
}

@(private = "file", rodata)
LIGHT_POINTS := [?]Light_Point {
  {0, .Night},
  {4, .Night},
  {7, .Morning},
  {10, .Day},
  {16, .Day},
  {19, .Dusk},
  {22, .Night},
  {24, .Night},
}

@(private = "file")
LANTERN_EDGES :: [2]f32{0.4, 0.8}
@(private = "file")
MIST_EDGES :: [2]f32{0.4, 1}
@(private = "file")
FIREFLY_EDGES :: [2]f32{0.4, 1}

@(private)
daylight_at :: proc(rules: ^game.State) -> Daylight {
  return daylight_of(game.time_of_day(rules))
}

@(private)
time_control :: proc(c: ^Context, rules: ^game.State) {
  group, name := "Time", "Hour of the day"
  key := shared.knob_key(group, name)
  chosen, changed := shared.tweaks_find(c.tweaks, key)
  if changed {
    shared.tweaks_remove(c.tweaks, key)
  }
  if rules.online.role != .Alone {
    return
  }
  hour := f32(game.time_of_day(rules)) / game.HOUR_TICKS
  if changed {
    hour = chosen
    c.frame.order = game.order_of_time(int(math.round(hour * game.HOUR_MINUTES)))
  }
  knob(c, group, name, hour, 0, game.DAY_HOURS)
}

@(private)
daylight_of :: proc(time: int) -> (day: Daylight) {
  hour := f32(time) / game.HOUR_TICKS
  index := 0
  for index < len(LIGHT_POINTS) - 2 && hour >= LIGHT_POINTS[index + 1].hour {
    index += 1
  }
  first, last := LIGHT_POINTS[index], LIGHT_POINTS[index + 1]
  a, b := &MOOD_LIGHTS[first.mood], &MOOD_LIGHTS[last.mood]
  part := (hour - first.hour) / (last.hour - first.hour)
  day = {
    sun_color    = linalg.lerp(a.sun_color, b.sun_color, part),
    ambient_up   = linalg.lerp(a.ambient_up, b.ambient_up, part),
    ambient_down = linalg.lerp(a.ambient_down, b.ambient_down, part),
    lamps        = math.lerp(a.lamps, b.lamps, part),
    shadow       = math.lerp(a.shadow, b.shadow, part),
    haze         = linalg.lerp(a.haze, b.haze, part),
    lit          = math.smoothstep(
      LANTERN_EDGES[0],
      LANTERN_EDGES[1],
      math.lerp(a.lit, b.lit, part),
    ),
    mist         = math.smoothstep(MIST_EDGES[0], MIST_EDGES[1], math.lerp(a.mist, b.mist, part)),
    fireflies    = math.smoothstep(
      FIREFLY_EDGES[0],
      FIREFLY_EDGES[1],
      math.lerp(a.fireflies, b.fireflies, part),
    ),
    lamp_shadows = a.lamp_shadows if part < 0.5 else b.lamp_shadows,
  }
  if first.mood == .Day && last.mood == .Dusk {
    day.lamp_shadows = true
  }
  if (first.mood == .Night) != (last.mood == .Night) {
    light := a if part < 0.5 else b
    day.sun = light.sun
    day.sun_color = light.sun_color * abs(1 - 2 * part)
    return day
  }
  day.sun = sun_at(hour)
  return day
}

@(private = "file")
sun_at :: proc(hour: f32) -> [3]f32 {
  morning, noon := f32(game.MOOD_HOURS[.Morning]), f32(game.MOOD_HOURS[.Day])
  dusk := f32(game.MOOD_HOURS[.Dusk])
  if hour < morning || hour > dusk {
    return MOOD_LIGHTS[.Night].sun
  }
  if hour < noon {
    part := (hour - morning) / (noon - morning)
    return linalg.lerp(MOOD_LIGHTS[.Morning].sun, MOOD_LIGHTS[.Day].sun, part)
  }
  return linalg.lerp(MOOD_LIGHTS[.Day].sun, MOOD_LIGHTS[.Dusk].sun, (hour - noon) / (dusk - noon))
}

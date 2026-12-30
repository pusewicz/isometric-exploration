package view

import "../game"
import "../shared"

@(private = "file")
SAMPLES :: 4
@(private = "file")
FINE_SAMPLES :: 2

@(private = "file")
Mood_Light :: struct {
  sun:          [3]f32,
  sun_color:    [3]f32,
  ambient_up:   [3]f32,
  ambient_down: [3]f32,
  lamps:        f32,
  shadow:       f32,
}

@(private = "file", rodata)
MOOD_LIGHTS := [shared.Mood]Mood_Light {
  .Day = {
    sun = {-0.72, 1.40, 0.30},
    sun_color = {1.42, 1.30, 1.08},
    ambient_up = {0.33, 0.37, 0.48},
    ambient_down = {0.27, 0.23, 0.26},
    lamps = 0.35,
    shadow = 0.48,
  },
  .Dusk = {
    sun = {-0.86, 0.50, 0.34},
    sun_color = {1.45, 0.74, 0.36},
    ambient_up = {0.24, 0.23, 0.33},
    ambient_down = {0.19, 0.14, 0.15},
    lamps = 0.9,
    shadow = 0.40,
  },
  .Night = {
    sun = {-0.45, 1.0, 0.30},
    sun_color = {0.19, 0.24, 0.36},
    ambient_up = {0.10, 0.12, 0.18},
    ambient_down = {0.07, 0.07, 0.09},
    lamps = 1.25,
    shadow = 0.35,
  },
  .Morning = {
    sun = {0.92, 0.62, 0.34},
    sun_color = {1.30, 0.96, 0.66},
    ambient_up = {0.31, 0.35, 0.45},
    ambient_down = {0.23, 0.22, 0.27},
    lamps = 0.6,
    shadow = 0.44,
  },
}

@(private)
look_prepare :: proc(c: ^Context, rules: ^game.State) -> (lamps: f32) {
  stage := c.stage
  mood := &MOOD_LIGHTS[rules.mood]
  look := "Look"
  sun := knob(c, look, "Sun", 1, 0, 2)
  ambient := knob(c, look, "Ambient", 1, 0, 2)
  stage.sun = mood.sun
  stage.sun_color = mood.sun_color * sun
  stage.ambient_up = mood.ambient_up * ambient
  stage.ambient_down = mood.ambient_down * ambient
  rain_prepare(c, rules)
  shadow := mood.shadow * (1 - 0.65 * clouds_prepare(c, rules.sky.clouds))
  shadow = max(shadow, lightning_prepare(c, rules))
  stage.wind = wind_at(stage.beat, rules.sky.wind)
  samples := FINE_SAMPLES if rules.resolution == .Fine else SAMPLES
  stage.samples =
    2 * int(knob(c, look, "Sample pairs", f32(samples) / 2, 1, shared.MAX_SAMPLES / 2) + 0.5)
  stage.occlusion_radius = knob(c, look, "Occlusion size", 1.1, 0.1, 3)
  stage.occlusion = knob(c, look, "Occlusion power", 1.5, 0, 4)
  stage.look = {
    0  = knob(c, look, "Shadow depth", shadow, 0, 1),
    1  = knob(c, look, "Metal shine", 1.0, 0, 2),
    2  = knob(c, look, "Contrast", 1.12, 0.5, 2),
    3  = knob(c, look, "Color", 1.0, 0, 2),
    4  = knob(c, look, "Brightness", 1, 0.5, 2),
    5  = knob(c, look, "Grain", 0.004, 0, 0.2),
    6  = knob(c, look, "Dither power", 0.012, 0, 0.3),
    7  = knob(c, look, "Relief", 1, 0, 4),
    8  = knob(c, look, "Worn edges", 0.6, 0, 2),
    9  = knob(c, look, "Figure light", 0.85, 0, 3),
    10 = knob(c, look, "Reflections", 1, 0, 2),
    11 = knob(c, look, "Ripples", 1, 0, 4) * (1 + 2 * rules.sky.rain),
    12 = knob(c, look, "Dust", 0.42, 0, 1),
    13 = knob(c, look, "Smooth edges", 1, 0, 1),
    14 = knob(c, look, "Dirt", 1, 0, 2),
  }
  stage.features = rules.features
  stage.resolution = rules.resolution
  palette_fill(c, rules.palette)
  return mood.lamps * knob(c, look, "Lamps", 1, 0, 3)
}

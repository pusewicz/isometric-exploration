package view

import "core:math/linalg"

import "../game"
import "../shared"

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
    sun = {-0.56, 0.98, 0.50},
    sun_color = {1.10, 1.01, 0.87},
    ambient_up = {0.52, 0.51, 0.51},
    ambient_down = {0.42, 0.36, 0.31},
    lamps = 0.35,
    shadow = 0.62,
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
  stage.samples = 2 * int(knob(c, look, "Samples", 4, 2, shared.MAX_SAMPLES) / 2 + 0.5)
  stage.occlusion_radius = knob(c, look, "Occlusion size", 1.1, 0.1, 3)
  stage.occlusion = knob(c, look, "Occlusion power", 1.5, 0, 4)
  stage.look = {
    0 = knob(c, look, "Shadow depth", mood.shadow, 0, 1),
    1 = knob(c, look, "Metal shine", 0.5, 0, 2),
    2 = knob(c, look, "Contrast", 1.05, 0.5, 2),
    3 = knob(c, look, "Color", 0.92, 0, 2),
    4 = knob(c, look, "Brightness", 1, 0.5, 2),
    5 = knob(c, look, "Grain", 0.012, 0, 0.2),
    6 = knob(c, look, "Dither power", 0.012, 0, 0.3),
    7 = knob(c, look, "Relief", 1, 0, 4),
  }
  stage.features = rules.features
  stage.resolution = rules.resolution
  palette_fill(c, rules.palette)
  return mood.lamps * knob(c, look, "Lamps", 1, 0, 3)
}

@(private)
flicker :: proc(c: ^Context, index: int) -> f32 {
  step := c.tick * SLOW_STEPS_PER_SECOND / shared.TICKS_PER_SECOND
  return linalg.lerp(f32(0.82), 1.08, random(step, index))
}

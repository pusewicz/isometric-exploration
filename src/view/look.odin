package view

import "../game"
import "../shared"

@(private = "file")
SAMPLES :: 4
@(private = "file")
FINE_SAMPLES :: 2

@(private)
keep_reach :: proc(stage: ^shared.Stage) -> [2]f32 {
  return shared.KEEP_REACH if stage.potato else {}
}

@(private)
resolution_seen :: proc(rules: ^game.State, potato: bool) -> shared.Resolution {
  return .Normal if potato && rules.resolution == .Fine else rules.resolution
}

@(private)
look_prepare :: proc(c: ^Context, rules: ^game.State, blood: ^Blood) -> (lamps: f32) {
  stage := c.stage
  day := &c.day
  look := "Look"
  sun := knob(c, look, "Sun", 1, 0, 2)
  ambient := knob(c, look, "Ambient", 1, 0, 2)
  stage.sun = day.sun
  stage.sun_color = day.sun_color * sun
  stage.ambient_up = day.ambient_up * ambient
  stage.ambient_down = day.ambient_down * ambient
  rain_prepare(c, rules)
  shadow := day.shadow * (1 - 0.65 * clouds_prepare(c, rules.sky.clouds))
  shadow = max(shadow, lightning_prepare(c, rules))
  stage.wind = wind_at(stage.beat, rules.sky.wind)
  stage.wind.travelled = gust_travel(stage.time - stage.beat)
  stage.resolution = resolution_seen(rules, stage.potato)
  samples := FINE_SAMPLES if stage.potato || stage.resolution == .Fine else SAMPLES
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
  swept := "Swept light"
  stage.sweep = {
    power  = knob(c, swept, "Amount", 1, 0, 1),
    lamps  = knob(c, swept, "Lamp glow", 1, 0, 4),
    sky    = knob(c, swept, "Sky", 0.7, 0, 1),
    bounce = knob(c, swept, "Bounce", 1, 0, 3),
    reach  = knob(c, swept, "Reach", 5, 1, 20),
  }
  rays := "Ray tracing"
  stage.rays = {
    power    = knob(c, rays, "Amount", 1, 0, 1),
    softness = knob(c, rays, "Soft shadows", 1, 0, 3),
  }
  stage.features = rules.features
  fireflies := fireflies_amount(day, &rules.sky) > 0
  palette_fill(
    c,
    rules.palette,
    fireflies,
    ghost_is_near(stage, rules),
    blood_is_near(stage, blood, rules),
  )
  return day.lamps * knob(c, look, "Lamps", 1, 0, 3)
}

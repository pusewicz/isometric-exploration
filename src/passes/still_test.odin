#+build !js
package passes

import "core:testing"

import "../shared"

@(private = "file")
BEAT :: 6

@(private = "file")
Seen :: struct {
  wholes: int,
  most:   int,
  starts: int,
  drift:  f32,
}

@(private = "file")
Watch :: struct {
  speed:  [2]f32,
  hertz:  f32,
  lines:  int,
  start:  int,
  stop:   int,
  beat:   int,
  frames: int,
  uneven: bool,
}

@(private = "file")
FASTEST :: 0.98 * shared.VIEW_UNITS / 60

@(private = "file")
watch :: proc(options: Watch) -> (seen: Seen) {
  still: Still
  view: Still_View
  grid := shared.stage_grid({options.lines * 16 / 9, options.lines}, .Fine)
  margin := still_margin(grid)
  last: int
  for index in 0 ..< options.frames {
    tick := int(f32(index) * 60 / options.hertz + 0.01)
    if options.uneven && index % 5 == 3 {
      tick += 1
    }
    tick = max(tick, last)
    last = tick
    center := options.speed * f32(clamp(tick - options.start, 0, options.stop))
    place := shared.grid_corner(grid, center / {1, shared.PITCH_SINE})
    view.time = f32(tick) / 60
    view.beat = f32(tick / options.beat)
    view.margin = f32(margin)
    view.place = place
    plan := still_plan(&still, &view, false)
    if index > 0 {
      seen.wholes += int(plan.whole)
      seen.most = max(seen.most, card(plan.steps))
      seen.starts += int(plan.starts)
    }
    offset := view.place - still.anchor
    seen.drift = max(seen.drift, abs(offset.x), abs(offset.y))
  }
  return seen
}

@(test)
still_view_is_drawn_once_for_each_beat :: proc(t: ^testing.T) {
  seen := watch({hertz = 60, lines = 720, beat = BEAT, frames = BEAT * 20})
  testing.expect_value(t, seen, Seen{most = 1, starts = 19})
}

@(test)
nothing_is_drawn_again_when_the_time_stops :: proc(t: ^testing.T) {
  seen := watch({hertz = 60, lines = 720, beat = 1000, frames = 200})
  testing.expect_value(t, seen, Seen{})
}

@(test)
moving_view_has_no_slow_frame :: proc(t: ^testing.T) {
  ways := [?][2]f32{{1, 0}, {0, -1}, {-0.7071, 0.7071}, {0.3, 0.1}}
  for lines in ([?]int{360, 540, 720, 899}) {
    for hertz in ([?]f32{30, 48, 60, 75, 90, 120, 144, 165, 240}) {
      for way in ways {
        for part in 1 ..= 8 {
          for start in 1 ..= BEAT {
            options := Watch {
              speed  = way * FASTEST * f32(part) / 8,
              hertz  = hertz,
              lines  = lines,
              start  = start,
              stop   = 90 + start * 3,
              beat   = BEAT,
              frames = 200,
            }
            seen := watch(options)
            if hertz < 60 {
              testing.expectf(t, seen.wholes <= 1, "%v: %v", options, seen)
            } else {
              testing.expectf(t, seen.wholes == 0 && seen.most == 1, "%v: %v", options, seen)
            }
            options.uneven = true
            seen = watch(options)
            testing.expectf(t, seen.wholes <= 5, "%v: %v", options, seen)
            options.uneven = false
            for beat in ([?]int{2, 4, 12}) {
              if hertz < 60 {
                continue
              }
              options.beat = beat
              seen = watch(options)
              testing.expectf(t, seen.wholes <= 1, "%v: %v", options, seen)
            }
          }
        }
      }
    }
  }
}

@(test)
people_keep_their_rate_with_fewer_frames :: proc(t: ^testing.T) {
  for period in 1 ..= 12 {
    BEATS :: 30
    seen := watch({hertz = 60, lines = 720, beat = period, frames = period * BEATS})
    testing.expectf(t, seen.starts >= BEATS - 3, "%d frames: %v", period, seen)
  }
}

@(test)
jump_and_turned_view_are_drawn_whole :: proc(t: ^testing.T) {
  still: Still
  view := Still_View {
    margin = 28,
  }
  testing.expect(t, still_plan(&still, &view, false).whole)
  view.place = {500, 0}
  plan := still_plan(&still, &view, false)
  testing.expect(t, plan.whole)
  testing.expect_value(t, plan.steps, ~Still_Steps{})
  testing.expect_value(t, still.anchor, view.place)
  for _ in 0 ..< 3 {
    testing.expect(t, still_plan(&still, &view, true).whole)
  }
}

@(test)
change_of_the_light_does_not_wait_for_a_beat :: proc(t: ^testing.T) {
  still: Still
  view := Still_View {
    margin = 28,
  }
  still_plan(&still, &view, false)
  view.values[0] = 1
  testing.expect(t, still_plan(&still, &view, false).starts)
  still_plan(&still, &view, false)
  still_plan(&still, &view, false)
  testing.expect(t, still.left & SHOWN_STEPS == {})
  view.features = {.Shadows}
  testing.expect(t, still_plan(&still, &view, false).whole)
}

@(test)
late_models_show_also_when_the_time_stops :: proc(t: ^testing.T) {
  still: Still
  view := Still_View {
    margin = 14,
    parts  = {.Camp},
  }
  for _ in 0 ..< 10 {
    still_plan(&still, &view, false)
  }
  testing.expect_value(t, still_plan(&still, &view, false).steps, Still_Steps{})
  view.parts += {.East}
  testing.expect(t, still_plan(&still, &view, false).starts)
  for _ in 0 ..< 10 {
    still_plan(&still, &view, false)
  }
  testing.expect_value(t, still.drawn.parts, view.parts)
  testing.expect_value(t, still_plan(&still, &view, false).steps, Still_Steps{})
}

@(test)
all_values_fit_in_the_view :: proc(t: ^testing.T) {
  stage := new(shared.Stage)
  defer free(stage)
  shared.stage_clear(stage)
  append(&stage.instances, shared.Instance{}, shared.Instance{flags = {.Glowing}})
  view := still_view(stage, {3, 4}, 28, {})
  testing.expect_value(t, view.solid, 1)
  testing.expect_value(t, view.place, [2]f32{3, 4})
}

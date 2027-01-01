package passes

import "core:math"
import "core:math/linalg"

import "../shared"

@(private = "file")
NEAR_VALUE :: 0.02
@(private = "file")
MOST_TICKS :: 30
@(private = "file")
PACE_SHARE :: 0.15
@(private = "file")
MOST_FRAMES :: 6
@(private = "file")
STILL_VALUES :: 20 + shared.LOOK_VALUES

@(private)
Still_Step :: enum {
  Surfaces,
  Light,
  Edges,
  Rain_Map,
  Sweep,
}

@(private)
Still_Steps :: bit_set[Still_Step]

@(private)
SHOWN_STEPS :: Still_Steps{.Surfaces, .Light, .Edges}

@(private)
Still_View :: struct {
  place:    [2]f32,
  margin:   f32,
  time:     f32,
  beat:     f32,
  solid:    int,
  parts:    shared.Model_Parts,
  scene:    shared.Scene_Id,
  features: shared.Features,
  values:   [STILL_VALUES]f32,
}

@(private)
Still_Plan :: struct {
  steps:  Still_Steps,
  starts: bool,
  whole:  bool,
  lead:   [2]f32,
}

@(private)
Still :: struct {
  ready:  bool,
  left:   Still_Steps,
  drawn:  Still_View,
  anchor: [2]f32,
  next:   [2]f32,
  place:  [2]f32,
  time:   f32,
  speed:  [2]f32,
  pace:   f32,
  beat:   f32,
  frames: int,
  period: int,
}

@(private)
still_margin :: proc(grid: shared.Stage_Grid) -> int {
  return int(math.round(shared.KEEP_UNITS / grid.unit))
}

@(private)
still_view :: proc(
  stage: ^shared.Stage,
  place: [2]f32,
  margin: int,
  parts: shared.Model_Parts,
) -> (
  view: Still_View,
) {
  view.place = place
  view.margin = f32(margin)
  view.time = stage.time
  view.beat = stage.beat
  view.scene = stage.scene
  view.parts = parts
  view.features = stage.features
  for instance in stage.instances {
    if instance.flags & {.Blended, .Glowing, .Outlined, .Spilled} == {} {
      view.solid += 1
    }
  }
  values: [dynamic; STILL_VALUES]f32
  sun := linalg.normalize(stage.sun)
  append(&values, ..sun[:])
  append(&values, ..stage.sun_color[:])
  append(&values, ..stage.ambient_up[:])
  append(&values, ..stage.ambient_down[:])
  append(&values, ..stage.look[:])
  sweep := &stage.sweep
  append(&values, sweep.power, sweep.lamps, sweep.sky, sweep.bounce, sweep.reach)
  append(&values, stage.occlusion_radius, stage.occlusion, stage.clouds.light)
  assert(len(values) == STILL_VALUES)
  copy(view.values[:], values[:])
  return view
}

@(private)
still_plan :: proc(still: ^Still, view: ^Still_View, turned: bool) -> (plan: Still_Plan) {
  if turned || !still.ready {
    still^ = {
      period = MOST_FRAMES,
      beat   = view.beat,
      place  = view.place,
      time   = view.time,
      pace   = 1,
    }
    return still_start(still, view)
  }
  speed_measure(still, view)
  still.frames += 1
  if view.beat != still.beat {
    still.beat = view.beat
    still.period = clamp(still.frames, 1, MOST_FRAMES)
    still.frames = 0
  }
  again := frames_to_show(still)
  most := steps_in_frame(still)
  left := (card(still.left & SHOWN_STEPS) + most - 1) / most
  if is_other_world(&still.drawn, view) {
    return still_start_whole(still, view)
  }
  next := still.next if left > 0 else still.anchor
  wait := max(left - 1, 0)
  good := is_covered(still, view, next, wait)
  good &= left == 1 || is_covered(still, view, next, wait + again - 1, 1)
  good &= left > 0 || !is_changed(&still.drawn, view, still.left == {})
  if !good && is_covered(still, view, still.anchor, 0) {
    ahead := left == 1 && is_covered(still, view, next, 1)
    if !ahead && (left == 0 || is_covered(still, view, still.anchor, again - 2)) {
      return still_start(still, view)
    }
  }
  arrived := is_covered(still, view, next, 0)
  if !is_covered(still, view, still.anchor, 0) {
    if left == 0 || !arrived {
      return still_start_whole(still, view)
    }
    most = max(most, card(still.left & SHOWN_STEPS))
  } else if left == 1 && !arrived {
    return {}
  }
  plan.steps = still_take(still, most)
  return plan
}

@(private = "file")
still_start_whole :: proc(still: ^Still, view: ^Still_View) -> Still_Plan {
  still.ready = false
  return still_start(still, view)
}

@(private = "file")
still_start :: proc(still: ^Still, view: ^Still_View) -> (plan: Still_Plan) {
  plan.starts = true
  plan.lead = linalg.round(still.speed * still.pace * lead_frames(still, view))
  plan.whole = !still.ready
  still.drawn = view^
  still.next = view.place + plan.lead
  still.left = ~Still_Steps{}
  plan.steps = still_take(still, len(Still_Step) if plan.whole else steps_in_frame(still))
  return plan
}

@(private = "file")
still_take :: proc(still: ^Still, most: int) -> (steps: Still_Steps) {
  for step in Still_Step {
    if step in still.left && card(steps) < most {
      steps += {step}
    }
  }
  still.left -= steps
  if .Edges in steps {
    still.anchor = still.next
    still.ready = true
  }
  return steps
}

@(private = "file")
speed_measure :: proc(still: ^Still, view: ^Still_View) {
  move := view.place - still.place
  ticks := math.round((view.time - still.time) * shared.TICKS_PER_SECOND)
  still.place = view.place
  still.time = view.time
  if ticks < 0 || ticks > MOST_TICKS || farthest(move) > view.margin * max(ticks, 1) {
    still.speed = {}
    return
  }
  still.pace += (ticks - still.pace) * PACE_SHARE
  if ticks > 0 {
    still.speed = move / ticks
  }
}

@(private = "file")
steps_in_frame :: proc(still: ^Still) -> int {
  return (len(Still_Step) + still.period - 1) / still.period
}

@(private = "file")
frames_to_show :: proc(still: ^Still) -> int {
  steps := steps_in_frame(still)
  return (card(SHOWN_STEPS) + steps - 1) / steps
}

@(private = "file")
lead_frames :: proc(still: ^Still, view: ^Still_View) -> f32 {
  before := f32(frames_to_show(still) - 1) if still.ready else 0
  most := f32(still.period - 1) / 2
  speed := farthest(still.speed)
  if speed * still.pace * most > view.margin - speed {
    most = max(view.margin - speed, 0) / (speed * still.pace)
  }
  return before + most
}

@(private = "file")
is_covered :: proc(
  still: ^Still,
  view: ^Still_View,
  anchor: [2]f32,
  frames: int,
  spare := f32(0),
) -> bool {
  place := view.place + still.speed * (still.pace * f32(frames) + spare)
  return farthest(place - anchor) <= view.margin
}

@(private = "file")
is_other_world :: proc(drawn, view: ^Still_View) -> bool {
  return drawn.scene != view.scene || drawn.features != view.features
}

@(private = "file")
is_changed :: proc(drawn, view: ^Still_View, finished: bool) -> bool {
  for value, index in view.values {
    if abs(value - drawn.values[index]) > NEAR_VALUE {
      return true
    }
  }
  changed := drawn.beat != view.beat || drawn.solid != view.solid || drawn.parts != view.parts
  return finished && changed
}

@(private = "file")
farthest :: proc(offset: [2]f32) -> f32 {
  return max(math.abs(offset.x), math.abs(offset.y))
}

package view

import "core:fmt"
import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
GRAVITY :: 12.3
@(private = "file")
HOOK_HEIGHT :: 0.35
@(private = "file")
LAMP_RADIUS :: 0.21
@(private = "file")
LAMP_LEAN :: 0.085
@(private = "file")
LAMP_DAMPING :: 0.10
@(private = "file")
LAMP_MEMORY :: 60
@(private = "file")
LAMP_STEP :: 0.1
@(private = "file")
LAMP_WIND :: 6.5
@(private = "file")
CLOTH_LIFT :: 5.5
@(private = "file")
CLOTH_RIPPLE :: 0.4
@(private = "file")
WARM_TICKS :: 480
@(private = "file")
CATCH_UP_TICKS :: 120

@(private = "file")
Cloth_Shape :: struct {
  name:     string,
  low:      [2]f32,
  high:     [2]f32,
  sag:      f32,
  billow:   f32,
  fastened: bit_set[Cloth_Edge;u8],
}

@(private = "file")
Cloth_Edge :: enum u8 {
  Corners,
  Front,
  Back,
}

@(private = "file", rodata)
CLOTH_SHAPES := [shared.CLOTHS]Cloth_Shape {
  {"wall_canvas", {-2.4, -1.35}, {2.4, 1.65}, 0.40, 0.17, {.Corners}},
  {"wall_awning", {-4.3, 3.1}, {-0.7, 4.8}, 0.16, 0.10, {.Front, .Back}},
}

@(private)
Sway :: struct {
  tick:  u64,
  ready: bool,
}

@(private)
Sway_Poses :: struct {
  hangers: [shared.MAX_HANGERS][3]f32,
}

@(private)
sway_prepare :: proc(
  c: ^Context,
  state: ^Sway,
  rules: ^game.State,
  physics: ^shared.Physics,
) -> (
  poses: Sway_Poses,
) {
  scene := physics_scene(c)
  chosen := knob(c, "Wind", "Box3D (0 or 1)", 1 if physics.preferred else 0, 0, 1) >= 0.5
  power := knob(c, "Wind", "Lamps and tent", 1, 0, 2)
  if chosen && physics.world != nil {
    moved := physics_follow(state, rules, physics, &scene)
    for hanger, index in scene.hangers {
      _ = hanger
      poses.hangers[index] = linalg.normalize(
        linalg.lerp([3]f32{0, -1, 0}, moved.hangers[index], power),
      )
    }
    for &cloth, index in c.stage.cloths {
      for &offset, point in cloth.offsets {
        offset = moved.cloths[index][point] * power
      }
    }
    return poses
  }
  state.ready = false
  past := wind_past(c.stage.beat, rules.sky.wind)
  for hanger, index in scene.hangers {
    lean := lamp_lean(&past, c.stage.beat, hanger.hook.xz) * power
    poses.hangers[index] = linalg.normalize([3]f32{lean.x, -1, lean.y})
  }
  wind := wind_at(c.stage.beat, rules.sky.wind)
  for &cloth, index in c.stage.cloths {
    for &offset, point in cloth.offsets {
      u, v := cloth_uv(point)
      offset = cloth_billow(&wind, c.stage.beat, scene.cloths[index][point], u, v, index) * power
    }
  }
  return poses
}

@(private = "file")
wind_push :: proc(wind: ^shared.Wind, place: [2]f32, time: f32) -> [2]f32 {
  gust := gust_at(wind, place)
  phase := linalg.dot(place, [2]f32{0.7, 0.9})
  along :=
    0.12 +
    gust * (0.70 + 0.30 * math.sin(time * 5.1 + phase) + 0.22 * math.sin(time * 7.3 + phase * 1.7))
  across :=
    gust * (0.26 * math.sin(time * 6.2 + phase * 2.3) + 0.12 * math.sin(time * 3.7 + phase))
  side := [2]f32{-wind.way.y, wind.way.x}
  return (wind.way * along + side * across) * wind.strength
}

@(private)
Wind_Past :: [LAMP_MEMORY]shared.Wind

@(private)
wind_past :: proc(time, strong: f32) -> (past: Wind_Past) {
  for &wind, index in past {
    wind = wind_at(time - moment_ago(index), strong)
  }
  return past
}

@(private = "file")
moment_ago :: proc(index: int) -> f32 {
  return (f32(index) + 0.5) * LAMP_STEP
}

@(private)
lamp_lean :: proc(past: ^Wind_Past, time: f32, place: [2]f32) -> (lean: [2]f32) {
  speed := math.sqrt(f32(GRAVITY) / HOOK_HEIGHT)
  ring := speed * math.sqrt(f32(1 - LAMP_DAMPING * LAMP_DAMPING))
  for &wind, index in past {
    ago := moment_ago(index)
    answer := math.exp(-LAMP_DAMPING * speed * ago) * math.sin(ring * ago) * speed * speed / ring
    lean += wind_push(&wind, place, time - ago) * answer * LAMP_STEP
  }
  return lean * LAMP_LEAN
}

@(private = "file")
cloth_uv :: proc(point: int) -> (u, v: f32) {
  u = f32(point % shared.CLOTH_COLUMNS) / (shared.CLOTH_COLUMNS - 1)
  v = f32(point / shared.CLOTH_COLUMNS) / (shared.CLOTH_ROWS - 1)
  return u, v
}

@(private = "file")
cloth_billow :: proc(
  wind: ^shared.Wind,
  time: f32,
  place: [3]f32,
  u, v: f32,
  index: int,
) -> [3]f32 {
  shape := &CLOTH_SHAPES[index]
  across, down := math.sin(math.PI * u), math.sin(math.PI * v)
  free := (0.75 + 0.25 * across) * down
  if .Corners in shape.fastened {
    free = 0.45 * (across + down) + 0.10 * across * down
  }
  gust := gust_at(wind, place.xz)
  phase := linalg.dot(wind.way, place.xz) * 2.1 - time * 6.5
  ripple := math.sin(phase) + 0.5 * math.sin(phase * 1.6 + u * 4)
  lift := gust * (0.75 + CLOTH_RIPPLE * ripple) + 0.06 * ripple
  height := shape.billow * wind.strength * free * lift
  return {wind.way.x * height * 0.35, height, wind.way.y * height * 0.35}
}

@(private = "file")
physics_scene :: proc(c: ^Context) -> (scene: shared.Physics_Scene) {
  scene.gravity = GRAVITY
  for index in 0 ..< shared.MAX_HANGERS {
    buffer: [shared.PACK_NAME]u8
    node, found := shared.pack_node(&c.pack, fmt.bprintf(buffer[:], "lantern_%d", index))
    if !found {
      break
    }
    rows := shared.pack_rows(&c.pack.nodes[node])
    hook := [3]f32{rows[0].w, rows[1].w + HOOK_HEIGHT, rows[2].w}
    append(&scene.hangers, shared.Hanger{hook, HOOK_HEIGHT, LAMP_RADIUS})
  }
  for &shape, index in CLOTH_SHAPES {
    rows := node_rows(c, shape.name)
    size := shape.high - shape.low
    c.stage.cloths[index].low = shape.low
    c.stage.cloths[index].size = size
    for &place, point in scene.cloths[index] {
      u, v := cloth_uv(point)
      sag := shape.sag * math.sin(math.PI * v)
      if .Corners in shape.fastened {
        sag *= math.sin(math.PI * u)
      }
      local := [4]f32{shape.low.x + size.x * u, 2.4 - sag, shape.low.y + size.y * v, 1}
      place = {linalg.dot(rows[0], local), linalg.dot(rows[1], local), linalg.dot(rows[2], local)}
      corner := (u == 0 || u == 1) && (v == 0 || v == 1)
      if (.Corners in shape.fastened && corner) ||
         (.Back in shape.fastened && v == 0) ||
         (.Front in shape.fastened && v == 1) {
        scene.fastened[index] += {point}
      }
    }
  }
  return scene
}

@(private = "file")
physics_follow :: proc(
  state: ^Sway,
  rules: ^game.State,
  physics: ^shared.Physics,
  scene: ^shared.Physics_Scene,
) -> (
  poses: shared.Physics_Poses,
) {
  if !state.ready || rules.tick < state.tick || rules.tick > state.tick + CATCH_UP_TICKS {
    physics.start(physics.world, scene)
    state.ready = true
    state.tick = rules.tick - min(rules.tick, WARM_TICKS)
    for back := WARM_TICKS; back > int(rules.tick - state.tick); back -= 1 {
      physics_tick(rules, physics, scene, f32(int(rules.tick % TIME_WRAP) - back))
    }
  }
  for state.tick < rules.tick {
    physics_tick(rules, physics, scene, f32(state.tick % TIME_WRAP))
    state.tick += 1
  }
  physics.poses(physics.world, &poses)
  return poses
}

@(private = "file")
physics_tick :: proc(
  rules: ^game.State,
  physics: ^shared.Physics,
  scene: ^shared.Physics_Scene,
  tick: f32,
) {
  time := tick * shared.TICK_SECONDS
  wind := wind_at(time, rules.sky.wind)
  forces: shared.Physics_Wind
  for hanger, index in scene.hangers {
    push := wind_push(&wind, hanger.hook.xz, time)
    size := linalg.length(push)
    forces.hangers[index] = [3]f32{push.x, 0, push.y} * (LAMP_WIND / max(math.sqrt(size), 0.01))
  }
  for &cloth, index in scene.cloths {
    for place, point in cloth {
      push := wind_push(&wind, place.xz, time)
      along := linalg.dot(push, wind.way)
      forces.cloths[index][point] = {push.x, along, push.y} * {3, CLOTH_LIFT, 3}
    }
  }
  physics.step(physics.world, &forces, shared.TICK_SECONDS)
}

@(private)
cloth_custom :: proc(name: string) -> f32 {
  for &shape, index in CLOTH_SHAPES {
    if shape.name == name {
      return f32(shared.CLOTH_CUSTOM + index)
    }
  }
  return 0
}

@(private = "file")
hang_turn :: proc(down: [3]f32) -> matrix[3, 3]f32 {
  return linalg.matrix3_from_quaternion(
    linalg.quaternion_between_two_vector3([3]f32{0, -1, 0}, down),
  )
}

@(private)
hang_point :: proc(point, lantern, down: [3]f32) -> [3]f32 {
  hook := lantern + {0, HOOK_HEIGHT, 0}
  return hook + hang_turn(down) * (point - hook)
}

@(private)
hang :: proc(rows: [3][4]f32, down: [3]f32) -> (hung: [3][4]f32) {
  turn := hang_turn(down)
  place := [3]f32{rows[0].w, rows[1].w, rows[2].w}
  moved := hang_point(place, place, down)
  for column in 0 ..< 3 {
    axis := turn * [3]f32{rows[0][column], rows[1][column], rows[2][column]}
    for row in 0 ..< 3 {
      hung[row][column] = axis[row]
    }
  }
  for row in 0 ..< 3 {
    hung[row].w = moved[row]
  }
  return hung
}

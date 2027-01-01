package view

import "core:fmt"
import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
GRAVITY :: 12.3
@(private = "file")
DOWN :: [3]f32{0, -1, 0}
@(private = "file")
HOOK_HEIGHT :: 0.35
@(private = "file")
LAMP_RADIUS :: 0.21
@(private = "file")
LAMP_WIND :: 6.5
@(private = "file")
CLOTH_LIFT :: 5.5
@(private = "file")
WARM_TICKS :: 480
@(private = "file")
CATCH_UP_TICKS :: 30
@(private = "file")
BLAST_TICKS :: 5
@(private = "file")
BLAST_PUSH :: 95
@(private = "file")
BLAST_ROOM :: 3
@(private = "file")
BELL_BLAST :: 0.35

@(private = "file")
Cloth_Shape :: struct {
  name:     string,
  low:      [2]f32,
  high:     [2]f32,
  sag:      f32,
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
  {"wall_canvas", {-2.4, -1.35}, {2.4, 1.65}, 0.40, {.Corners}},
  {"wall_awning", {-4.3, 3.1}, {-0.7, 4.8}, 0.16, {.Front, .Back}},
}

@(private)
Sway :: struct {
  tick:  u64,
  ready: bool,
  scene: shared.Physics_Scene,
}

@(private)
Sway_Poses :: struct {
  hangers: [shared.MAX_HANGERS][3]f32,
}

@(private)
sway_prepare :: proc(
  c: ^Context,
  state: ^Sway,
  feel: ^Feel,
  rules: ^game.State,
  physics: ^shared.Physics,
) -> (
  poses: Sway_Poses,
) {
  power := knob(c, "Wind", "Lamps and tent", 1, 0, 2)
  poses.hangers = DOWN
  if physics.world == nil {
    return poses
  }
  moved := physics_follow(c, state, feel, rules, physics)
  for _, index in state.scene.hangers {
    poses.hangers[index] = linalg.normalize(linalg.lerp(DOWN, moved.hangers[index], power))
  }
  for &shape, index in CLOTH_SHAPES {
    cloth := &c.stage.cloths[index]
    cloth.low = shape.low
    cloth.size = shape.high - shape.low
    for &offset, point in cloth.offsets {
      offset = moved.cloths[index][point] * power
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

@(private = "file")
cloth_uv :: proc(point: int) -> (u, v: f32) {
  u = f32(point % shared.CLOTH_COLUMNS) / (shared.CLOTH_COLUMNS - 1)
  v = f32(point / shared.CLOTH_COLUMNS) / (shared.CLOTH_ROWS - 1)
  return u, v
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
  c: ^Context,
  state: ^Sway,
  feel: ^Feel,
  rules: ^game.State,
  physics: ^shared.Physics,
) -> (
  poses: shared.Physics_Poses,
) {
  if !state.ready {
    state.ready = true
    state.scene = physics_scene(c)
    state.tick = rules.tick
    physics.start(physics.world, &state.scene)
    for back := WARM_TICKS; back > 0; back -= 1 {
      physics_tick(rules, physics, &state.scene, f32(int(rules.tick % TIME_WRAP) - back), {})
    }
  }
  gap := max(rules.tick, state.tick) - min(rules.tick, state.tick)
  if gap > CATCH_UP_TICKS {
    state.tick = rules.tick
  }
  for state.tick < rules.tick {
    blast := blast_at(feel, rules, state.tick)
    physics_tick(rules, physics, &state.scene, f32(state.tick % TIME_WRAP), blast)
    state.tick += 1
  }
  physics.poses(physics.world, &poses)
  return poses
}

@(private = "file")
Blast :: struct {
  at:    [3]f32,
  power: f32,
}

@(private = "file")
blast_at :: proc(feel: ^Feel, rules: ^game.State, tick: u64) -> Blast {
  shot := &rules.fight.shot
  if rules.fight.shots > 0 && tick + 1 >= shot.tick && tick < shot.tick + BLAST_TICKS {
    place := game.hex_place(shot.from)
    return {{place.x, 1.2, place.y}, 1}
  }
  if rung, ok := feel.used[.Bell].?; ok && tick + 1 >= rung && tick < rung + BLAST_TICKS {
    place := game.hex_place(game.LEVEL_SPOTS[.Bell].at)
    return {{place.x, 1.2, place.y}, BELL_BLAST}
  }
  return {}
}

@(private = "file")
blast_push :: proc(blast: Blast, place: [3]f32) -> [3]f32 {
  if blast.power <= 0 {
    return {}
  }
  away := place - blast.at
  far := linalg.length(away) / BLAST_ROOM
  return linalg.normalize0(away) * (BLAST_PUSH * blast.power / (1 + far * far))
}

@(private = "file")
physics_tick :: proc(
  rules: ^game.State,
  physics: ^shared.Physics,
  scene: ^shared.Physics_Scene,
  tick: f32,
  blast: Blast,
) {
  time := tick * shared.TICK_SECONDS
  wind := wind_at(time, rules.sky.wind)
  forces: shared.Physics_Wind
  for hanger, index in scene.hangers {
    push := wind_push(&wind, hanger.hook.xz, time)
    size := linalg.length(push)
    forces.hangers[index] = [3]f32{push.x, 0, push.y} * (LAMP_WIND / max(math.sqrt(size), 0.01))
    forces.hangers[index] += blast_push(blast, hanger.hook)
  }
  for &cloth, index in scene.cloths {
    for place, point in cloth {
      push := wind_push(&wind, place.xz, time)
      along := linalg.dot(push, wind.way)
      forces.cloths[index][point] = {push.x, along, push.y} * {3, CLOTH_LIFT, 3}
      forces.cloths[index][point] += blast_push(blast, place)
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
  return linalg.matrix3_from_quaternion(linalg.quaternion_between_two_vector3(DOWN, down))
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

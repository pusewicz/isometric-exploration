package view

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"

import "../shared"

GROUND_ID :: 1
FLAME_ID :: 3
ROOF_ID :: 4
WALL_ID :: 5
FIRST_ACTOR_ID :: 6
PUFF_ID :: 12
DEBRIS_ID :: 13
WATER_ID :: 14
FIRST_GUEST_ID :: 15
GUEST_IDS :: FIRST_PROP_ID - FIRST_GUEST_ID
FIRST_PROP_ID :: 20
PROP_IDS :: 230
RADIO_ID :: FIRST_PROP_ID + PROP_IDS
DEGREE :: math.PI / 180
LAMP_ROOM :: 0.35

Context :: struct {
  stage:  ^shared.Stage,
  frame:  ^shared.Frame,
  tweaks: ^shared.Tweaks,
  pack:   shared.Pack,
  time:   f32,
  tick:   int,
  part:   f32,
  day:    Daylight,
}

Draw :: struct {
  at:     [3]f32,
  turn:   [3]f32,
  scale:  [3]f32,
  lean:   f32,
  tint:   [3]f32,
  glow:   f32,
  id:     int,
  phase:  f32,
  custom: f32,
  tween:  f32,
  frame:  int,
  flags:  shared.Instance_Flags,
}

rgb :: proc(code: u32) -> [3]f32 {
  return {f32(code >> 16 & 255), f32(code >> 8 & 255), f32(code & 255)} / 255
}

knob :: proc(c: ^Context, group, name: string, initial, low, high: f32) -> f32 {
  key := shared.knob_key(group, name)
  value := initial
  if tweaked, ok := shared.tweaks_find(c.tweaks, key); ok {
    value = tweaked
  }
  append(&c.frame.knobs, shared.Knob{key, group, name, value, initial, low, high})
  return value
}

mesh_index :: proc(c: ^Context, name: string) -> int {
  index, ok := shared.pack_mesh(&c.pack, name)
  fmt.assertf(ok, "The pack of %v has no mesh %s", c.stage.scene, name)
  return index
}

mesh_frames :: proc(c: ^Context, mesh: int) -> int {
  return int(c.pack.meshes[mesh].frames)
}

draw :: proc {
  draw_mesh,
  draw_named,
}

draw_named :: proc(c: ^Context, name: string, options: Draw) {
  draw_mesh(c, mesh_index(c, name), options)
}

draw_mesh :: proc(c: ^Context, mesh: int, options: Draw) {
  scale := options.scale if options.scale != {} else [3]f32{1, 1, 1}
  tint := options.tint if options.tint != {} else [3]f32{1, 1, 1}
  frames := mesh_frames(c, mesh)
  rows := rows_of(options.at, options.turn, scale)
  rows[0].y += options.lean
  frame := (options.frame % frames + frames) % frames
  push(
    c,
    {
      rows = rows,
      tint = {tint.x, tint.y, tint.z, 1 + options.glow},
      id = f32(options.id & 255),
      phase = options.phase,
      custom = options.custom,
      tween = options.tween if frame + 1 < frames else 0,
      flags = options.flags,
      mesh = u32(mesh + frame),
    },
  )
}

draw_nodes :: proc(
  c: ^Context,
  prefix: string,
  flags := shared.Instance_Flags{},
  id := 0,
  glow: f32 = 0,
  solid_below: f32 = 0,
) {
  for &node, index in c.pack.nodes {
    name := shared.pack_text(&node.name)
    if node.mesh < 0 || !strings.has_prefix(name, prefix) {
      continue
    }
    rows := shared.pack_rows(&node)
    node_flags := flags
    if solid_below > 0 && box_top(rows, &c.pack.meshes[node.mesh]) < solid_below {
      node_flags -= {.Cut}
    }
    draw_node(c, index, rows, node_flags, id, glow)
  }
}

draw_node :: proc(
  c: ^Context,
  index: int,
  rows: [3][4]f32,
  flags := shared.Instance_Flags{},
  id := 0,
  glow: f32 = 0,
  tint := [3]f32{1, 1, 1},
) {
  node := &c.pack.nodes[index]
  push(
    c,
    {
      rows = rows,
      tint = {tint.x, tint.y, tint.z, 1 + glow},
      id = f32(id if id > 0 else FIRST_PROP_ID + index % PROP_IDS),
      phase = random(index),
      custom = cloth_custom(shared.pack_text(&node.name)),
      flags = flags,
      mesh = u32(node.mesh),
    },
  )
}

box_top :: proc(rows: [3][4]f32, mesh: ^shared.Pack_Mesh) -> f32 {
  top := rows[1].w
  for axis in 0 ..< 3 {
    top += max(rows[1][axis] * f32(mesh.low[axis]), rows[1][axis] * f32(mesh.high[axis]))
  }
  return top
}

node_rows :: proc(c: ^Context, name: string) -> [3][4]f32 {
  index, ok := shared.pack_node(&c.pack, name)
  fmt.assertf(ok, "The pack of %v has no node %s", c.stage.scene, name)
  return shared.pack_rows(&c.pack.nodes[index])
}

node_place :: proc(c: ^Context, name: string) -> [3]f32 {
  rows := node_rows(c, name)
  return {rows[0].w, rows[1].w, rows[2].w}
}

node_yaw :: proc(c: ^Context, name: string) -> f32 {
  rows := node_rows(c, name)
  return math.atan2(rows[0].z, rows[0].x)
}

light :: proc(
  c: ^Context,
  at: [3]f32,
  radius: f32,
  color: [3]f32,
  shadow := false,
  room: f32 = LAMP_ROOM,
) {
  append(&c.stage.lights, shared.Light{at, radius, color, 1 + room if shadow else 0})
}

random :: proc(index: int, salt := 0) -> f32 {
  value := u32(index) * 0x8da6b343 ~ u32(salt) * 0xd8163841
  value = (value ~ value >> 15) * 0x2c1b3c6d
  value = (value ~ value >> 12) * 0x297a2d39
  value ~= value >> 15
  return f32(value & 0xffffff) / 0x1000000
}

rows_of :: proc(at, turn, scale: [3]f32) -> (rows: [3][4]f32) {
  turned :=
    linalg.matrix3_rotate(turn.y, [3]f32{0, 1, 0}) *
    linalg.matrix3_rotate(turn.x, [3]f32{1, 0, 0}) *
    linalg.matrix3_rotate(turn.z, [3]f32{0, 0, 1})
  for row in 0 ..< 3 {
    rows[row] = {
      turned[row, 0] * scale.x,
      turned[row, 1] * scale.y,
      turned[row, 2] * scale.z,
      at[row],
    }
  }
  return rows
}

@(private)
push :: proc(c: ^Context, instance: shared.Instance) {
  added := append(&c.stage.instances, instance)
  assert(added == 1, "MAX_INSTANCES is too small")
}

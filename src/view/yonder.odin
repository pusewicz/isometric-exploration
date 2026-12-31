package view

import "core:math/linalg"
import "core:strings"

import "../game"
import "../shared"

@(private = "file")
YONDER_MARGIN :: 1.5
@(private = "file")
LONGEST_SHADOW :: 30
@(private = "file")
LONGEST_SHADOW_ON_CAMP :: 14
@(private = "file")
LOWEST_SHADOW :: 0.3
@(private = "file")
SHOWN_ABOVE :: shared.PITCH_COSINE / shared.PITCH_SINE
@(private = "file")
LAMP_REACH :: 10
@(private = "file")
LAMP_COLOR :: [3]f32{2.6, 1.0, 0.42}

@(private)
yonder_draw :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  low := rules.camera.value - game.VIEW_REACH - keep_reach(c.stage) - YONDER_MARGIN
  high := rules.camera.value + game.VIEW_REACH + keep_reach(c.stage) + YONDER_MARGIN
  sun := c.stage.sun
  slope := -sun.xz / max(sun.y, 0.05)
  bunker := bunker_at(rules)
  for &node, index in c.pack.nodes {
    if node.mesh < 0 || !strings.has_prefix(shared.pack_text(&node.name), "yonder") {
      continue
    }
    name := shared.pack_text(&node.name)
    rows, tint, glow := bunker_pose(&bunker, name, shared.pack_rows(&node))
    mesh := &c.pack.meshes[node.mesh]
    top := box_top(rows, mesh)
    first, last := box_sides(rows, mesh)
    length := linalg.length(slope) * top
    kept: f32 = 1
    if slope.x < 0 && length > LONGEST_SHADOW_ON_CAMP {
      kept = LONGEST_SHADOW_ON_CAMP / length
    }
    shadow := linalg.clamp(slope * top * kept, -LONGEST_SHADOW, LONGEST_SHADOW)
    near := linalg.min(first, first + shadow, first - {0, top * SHOWN_ABOVE})
    far := linalg.max(last, last + shadow)
    if !rules.turning && (near.x > high.x || near.y > high.y || far.x < low.x || far.y < low.y) {
      continue
    }
    flags: shared.Instance_Flags
    if top >= FIGURE_HEIGHT {
      flags += {.Cut}
    }
    if top < LOWEST_SHADOW {
      flags += {.No_Shadow}
    }
    if kept < 1 && .No_Shadow not_in flags {
      low_rows := rows
      low_rows[1] *= kept
      draw_node(c, index, low_rows, {.Only_Shadow})
      flags += {.No_Shadow}
    }
    if name == "yonder_lamp" {
      glow = 0.9 * c.day.lit
    }
    draw_node(c, index, rows, flags, glow = glow, tint = tint)
  }
  bunker_draw(c, rules, &bunker, lamps)
  lamp := node_place(c, "yonder_light")
  away := linalg.max(low - lamp.xz, lamp.xz - high)
  if c.day.lit > 0 && (rules.turning || max(away.x, away.y) < LAMP_REACH) {
    light(c, lamp, LAMP_REACH, LAMP_COLOR * lamps * c.day.lit)
  }
}

@(private)
box_sides :: proc(rows: [3][4]f32, mesh: ^shared.Pack_Mesh) -> (low, high: [2]f32) {
  low = {rows[0].w, rows[2].w}
  high = low
  for row, side in ([2][4]f32{rows[0], rows[2]}) {
    for axis in 0 ..< 3 {
      a, b := row[axis] * f32(mesh.low[axis]), row[axis] * f32(mesh.high[axis])
      low[side] += min(a, b)
      high[side] += max(a, b)
    }
  }
  return low, high
}

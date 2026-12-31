package view

import "core:math/linalg"
import "core:strings"

import "../game"
import "../shared"

@(private = "file")
YARD_MARGIN :: 4

@(private = "file")
SIDE_REACH :: 12
@(private = "file")
NODE_REACH :: 3
@(private = "file")
SHADOW_LENGTH :: 2
@(private = "file")
SHADOW_LOWEST :: 0.6

@(private)
yard_draw :: proc(c: ^Context, rules: ^game.State) {
  for &node, index in c.pack.nodes {
    if node.mesh < 0 || !strings.has_prefix(shared.pack_text(&node.name), "yard") {
      continue
    }
    rows := shared.pack_rows(&node)
    top := box_top(rows, &c.pack.meshes[node.mesh])
    reach := game.VIEW_REACH + keep_reach(c.stage) + {SIDE_REACH, NODE_REACH + SHADOW_LENGTH * top}
    away := linalg.abs([2]f32{rows[0].w, rows[2].w} - rules.camera.value)
    if !rules.turning && (away.x > reach.x || away.y > reach.y) {
      continue
    }
    flags: shared.Instance_Flags
    if top >= FIGURE_HEIGHT {
      flags += {.Cut}
    }
    if top < SHADOW_LOWEST {
      flags += {.No_Shadow}
    }
    draw_node(c, index, rows, flags)
  }
}

@(private)
yard_is_near :: proc(stage: ^shared.Stage, rules: ^game.State) -> bool {
  low, high := game.hex_place(game.LEVEL_YARD_LOW), game.hex_place(game.LEVEL_YARD_HIGH)
  away := linalg.max(low - rules.camera.value, rules.camera.value - high)
  reach := game.VIEW_REACH + keep_reach(stage) + YARD_MARGIN
  return rules.turning || (away.x < reach.x && away.y < reach.y)
}

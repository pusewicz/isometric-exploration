package view

import "core:math/linalg"
import "core:strings"

import "../game"
import "../shared"

@(private = "file")
YARD_MARGIN :: 4

@(private = "file")
SHADOW_REACH :: [2]f32{12, 10}

@(private)
yard_draw :: proc(c: ^Context, rules: ^game.State) {
  reach := game.VIEW_REACH + SHADOW_REACH
  for &node, index in c.pack.nodes {
    if node.mesh < 0 || !strings.has_prefix(shared.pack_text(&node.name), "yard") {
      continue
    }
    rows := shared.pack_rows(&node)
    away := linalg.abs([2]f32{rows[0].w, rows[2].w} - rules.camera.value)
    if !rules.turning && (away.x > reach.x || away.y > reach.y) {
      continue
    }
    top := box_top(rows, &c.pack.meshes[node.mesh])
    draw_node(c, index, rows, {.Cut} if top >= FIGURE_HEIGHT else {})
  }
}

@(private)
yard_is_near :: proc(rules: ^game.State) -> bool {
  low, high := game.hex_place(game.LEVEL_YARD_LOW), game.hex_place(game.LEVEL_YARD_HIGH)
  away := linalg.max(low - rules.camera.value, rules.camera.value - high)
  reach := game.VIEW_REACH + YARD_MARGIN
  return rules.turning || (away.x < reach.x && away.y < reach.y)
}

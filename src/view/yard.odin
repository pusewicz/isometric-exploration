package view

import "core:math/linalg"

import "../game"

@(private = "file")
YARD_MARGIN :: 4

@(private)
yard_is_near :: proc(rules: ^game.State) -> bool {
  low, high := game.hex_place(game.LEVEL_YARD_LOW), game.hex_place(game.LEVEL_YARD_HIGH)
  away := linalg.max(low - rules.camera.value, rules.camera.value - high)
  reach := game.VIEW_REACH + YARD_MARGIN
  return rules.turning || (away.x < reach.x && away.y < reach.y)
}

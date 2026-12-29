package view

import "../shared"

ATLAS :: #load("../../assets/atlas.png")

SOLID_SOURCE :: [2]f32{100, 20}
LIGHT :: shared.Color{0.92, 0.94, 0.96, 1}
ACCENT :: shared.Color{1.00, 0.80, 0.30, 1}
DARK :: shared.Color{0.09, 0.11, 0.19, 1}

draw_box :: proc(frame: ^shared.Frame, position, size: [2]f32, color: shared.Color) {
  shared.frame_sprite(frame, {position, size, SOLID_SOURCE, {1, 1}, color})
}

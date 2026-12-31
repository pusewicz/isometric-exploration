package view

import "../../build/atlas"
import "../shared"

ATLAS :: atlas.PICTURE

LIGHT :: shared.Color{0.92, 0.94, 0.96, 1}
ACCENT :: shared.Color{1.00, 0.80, 0.30, 1}
DARK :: shared.Color{0.09, 0.11, 0.19, 1}

Box :: atlas.Box

boxes_overlap :: proc(a, b: Box) -> bool {
  return(
    a.position.x < b.position.x + b.size.x &&
    b.position.x < a.position.x + a.size.x &&
    a.position.y < b.position.y + b.size.y &&
    b.position.y < a.position.y + a.size.y \
  )
}

solid_source :: proc() -> [2]f32 {
  return atlas.SOLID.position + atlas.SOLID.size / 2
}

draw_box :: proc(frame: ^shared.Frame, position, size: [2]f32, color: shared.Color) {
  shared.frame_sprite(frame, {position, size, solid_source(), {1, 1}, color})
}

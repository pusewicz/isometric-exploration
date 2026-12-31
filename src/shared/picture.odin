package shared

import "core:math"

CANVAS_SMALLEST :: [2]int{640, 360}
CANVAS_SMALLEST_TOUCH :: [2]int{320, 236}
TOUCH_PIXEL_POINTS :: 1.25
CONSOLE_WIDTH :: 160
PICTURE_KIND :: Picture_Kind.Window
MAX_SPRITES :: 4096

Picture_Kind :: enum {
  Fixed,
  Window,
}

Picture_Layout :: struct {
  pixels: [2]int,
  canvas: [2]int,
  scale:  int,
  world:  [2]int,
}

Color :: [4]f32

WHITE :: Color{1, 1, 1, 1}

Sprite :: struct {
  position: [2]f32,
  size:     [2]f32,
  source:   [2]f32,
  extent:   [2]f32,
  color:    Color,
}
Picture :: struct {
  layout:     Picture_Layout,
  background: Color,
  sprites:    [dynamic; MAX_SPRITES]Sprite,
  stage:      Stage,
}

Scene_Assets :: struct {
  models:    []u8,
  parts:     [Model_Part][]u8,
  loaded:    Model_Parts,
  textures:  []u8,
  materials: []Material,
}

Picture_Assets :: struct {
  atlas:  []u8,
  fire:   []u8,
  scenes: [Scene_Id]Scene_Assets,
}

picture_layout :: proc(
  output: [2]int,
  kind := PICTURE_KIND,
  touch_density: f32 = 0,
) -> Picture_Layout {
  if kind == .Fixed {
    return {pixels = CANVAS_SMALLEST, canvas = CANVAS_SMALLEST, scale = 1, world = CANVAS_SMALLEST}
  }
  pixels := [2]int{max(output.x, CANVAS_SMALLEST.x), max(output.y, CANVAS_SMALLEST.y)}
  scale := min(pixels.x / CANVAS_SMALLEST.x, pixels.y / CANVAS_SMALLEST.y)
  most := min(pixels.x / CANVAS_SMALLEST_TOUCH.x, pixels.y / CANVAS_SMALLEST_TOUCH.y)
  scale = max(scale, min(int(math.ceil(TOUCH_PIXEL_POINTS * touch_density)), most))
  return {pixels = pixels, canvas = pixels / scale, scale = scale, world = pixels}
}

layout_with_console :: proc(layout: Picture_Layout) -> Picture_Layout {
  layout := layout
  layout.world.x = layout.pixels.x - CONSOLE_WIDTH * layout.scale
  return layout
}

picture_clear :: proc(picture: ^Picture, layout: Picture_Layout) {
  picture.layout = layout
  picture.background = {0, 0, 0, 1}
  clear(&picture.sprites)
  stage_clear(&picture.stage)
}

picture_size :: proc(picture: ^Picture) -> [2]f32 {
  layout := &picture.layout
  return [2]f32{f32(layout.pixels.x), f32(layout.pixels.y)} / f32(layout.scale)
}

world_canvas :: proc(picture: ^Picture) -> [2]f32 {
  canvas := picture.layout.world / picture.layout.scale
  return {f32(canvas.x), f32(canvas.y)}
}

frame_sprite :: proc(frame: ^Frame, sprite: Sprite) {
  assert(append(&frame.sprites, sprite) == 1, "MAX_SPRITES is too small")
}

package passes

import "core:math"
import "core:math/linalg"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

import "../shared"
import "engine:renderer"

PLAN_CELL :: 0.15
PLAN_SIZE :: [2]int{512, 704}
PLAN_MIDDLE :: [2]int{192, 368}
@(private = "file")
COVER_HEIGHT :: 1.6
@(private = "file")
OPAQUE :: 127
@(private = "file")
COVERED :: 128

@(private = "file")
Slice :: struct {
  height:  f32,
  opacity: f32,
}

@(private = "file", rodata)
SLICES := [?]Slice{{0.35, 0.12}, {0.8, 0.3}, {1.3, 0.6}, {1.9, 1}}

@(private = "file", rodata)
SOLID_NODES := [?]string{"prop", "tall", "wall", "roof", "yard", "yonder"}

Plan_Cell :: struct {
  color:   [3]f32,
  weight:  f32,
  opacity: f32,
  covered: bool,
}

@(private)
plan_load :: proc(
  base: ^renderer.Renderer,
  pack: ^shared.Pack,
  materials: []shared.Material,
  tiles: renderer.Image,
) -> (
  texture: ^sdl.GPUTexture,
  ok: bool,
) {
  cells := make([]Plan_Cell, PLAN_SIZE.x * PLAN_SIZE.y, context.temp_allocator)
  plan_fill(cells, pack, materials, tile_colors(tiles))
  pixels := make([][4]u8, len(cells), context.temp_allocator)
  for &cell, index in cells {
    color := cell.color / max(cell.weight, 1e-6)
    bits := u8(clamp(cell.opacity, 0, 1) * OPAQUE + 0.5)
    pixels[index] = {
      u8(clamp(color.r, 0, 1) * 255 + 0.5),
      u8(clamp(color.g, 0, 1) * 255 + 0.5),
      u8(clamp(color.b, 0, 1) * 255 + 0.5),
      bits | (COVERED if cell.covered else 0),
    }
  }
  texture = renderer.texture_create(base, PLAN_SIZE, {.SAMPLER}) or_return
  renderer.texture_fill(base, texture, PLAN_SIZE, slice.to_bytes(pixels)) or_return
  return texture, true
}

plan_fill :: proc(
  cells: []Plan_Cell,
  pack: ^shared.Pack,
  materials: []shared.Material,
  colors: [][3]f32,
) {
  looks: [shared.MAX_MATERIALS]shared.Material
  for &name, index in pack.materials {
    if found, ok := shared.material_named(materials, shared.pack_text(&name), index); ok {
      looks[index] = materials[found]
    }
  }
  indices := slice.reinterpret([]u32le, pack.indices)
  for &node in pack.nodes {
    if node.mesh < 0 || !is_solid(shared.pack_text(&node.name)) {
      continue
    }
    rows := shared.pack_rows(&node)
    mesh := &pack.meshes[node.mesh]
    part := indices[mesh.first_index:][:mesh.index_count]
    for first := 0; first < len(part); first += 3 {
      corners: [3][3]f32
      paint: [3]f32
      kind: shared.Material_Kind
      for &corner, index in corners {
        vertex := &pack.vertices[int(mesh.first_vertex) + int(part[first + index])]
        at := [3]f32{f32(vertex.position.x), f32(vertex.position.y), f32(vertex.position.z)}
        for axis in 0 ..< 3 {
          corner[axis] = linalg.dot(rows[axis].xyz, at) + rows[axis].w
        }
        look := &looks[vertex.material]
        color := [3]f32{f32(look.color.r), f32(look.color.g), f32(look.color.b)}
        tone := linalg.floor(linalg.min(color * shared.pack_tone(vertex), 255) + 0.5) / 255
        if int(look.layer) < len(colors) {
          tone *= colors[look.layer]
        }
        paint += tone / 3
        kind = look.kind
      }
      if kind == .Cutout {
        continue
      }
      for cut in SLICES {
        slice_mark(cells, &corners, cut, paint)
      }
      if min(corners[0].y, corners[1].y, corners[2].y) > COVER_HEIGHT {
        cover_mark(cells, &corners)
      }
    }
  }
}

@(private = "file")
is_solid :: proc(name: string) -> bool {
  for prefix in SOLID_NODES {
    if strings.has_prefix(name, prefix) {
      return true
    }
  }
  return false
}

@(private = "file")
plan_place :: proc(at: [3]f32) -> [2]f32 {
  return at.xz / PLAN_CELL + {f32(PLAN_MIDDLE.x), f32(PLAN_MIDDLE.y)}
}

@(private = "file")
cell_at :: proc(cells: []Plan_Cell, place: [2]int) -> ^Plan_Cell {
  if place.x < 0 || place.y < 0 || place.x >= PLAN_SIZE.x || place.y >= PLAN_SIZE.y {
    return nil
  }
  return &cells[place.y * PLAN_SIZE.x + place.x]
}

@(private = "file")
slice_mark :: proc(cells: []Plan_Cell, corners: ^[3][3]f32, cut: Slice, paint: [3]f32) {
  ends: [2][2]f32
  count := 0
  for index in 0 ..< 3 {
    a, b := corners[index], corners[(index + 1) % 3]
    if (a.y > cut.height) == (b.y > cut.height) {
      continue
    }
    ends[count] = plan_place(linalg.lerp(a, b, (cut.height - a.y) / (b.y - a.y)))
    count += 1
  }
  if count < 2 {
    return
  }
  steps := int(math.ceil(linalg.length(ends[1] - ends[0]) * 2)) + 1
  for step in 0 ..= steps {
    place := linalg.floor(linalg.lerp(ends[0], ends[1], f32(step) / f32(steps)))
    cell := cell_at(cells, {int(place.x), int(place.y)})
    if cell == nil {
      continue
    }
    cell.opacity = max(cell.opacity, cut.opacity)
    cell.color += paint
    cell.weight += 1
  }
}

@(private = "file")
cover_mark :: proc(cells: []Plan_Cell, corners: ^[3][3]f32) {
  a, b, c := plan_place(corners[0]), plan_place(corners[1]), plan_place(corners[2])
  area := linalg.cross(b - a, c - a)
  if abs(area) < 1e-6 {
    return
  }
  low := linalg.floor(linalg.min(a, linalg.min(b, c)))
  high := linalg.floor(linalg.max(a, linalg.max(b, c)))
  for y in int(low.y) ..= int(high.y) {
    for x in int(low.x) ..= int(high.x) {
      middle := [2]f32{f32(x) + 0.5, f32(y) + 0.5}
      first := linalg.cross(b - a, middle - a) / area
      second := linalg.cross(c - b, middle - b) / area
      third := linalg.cross(a - c, middle - c) / area
      if min(first, second, third) < 0 {
        continue
      }
      if cell := cell_at(cells, {x, y}); cell != nil {
        cell.covered = true
      }
    }
  }
}

@(private = "file")
tile_colors :: proc(tiles: renderer.Image) -> [][3]f32 {
  size := tiles.size.x
  colors := make([][3]f32, tiles.size.y / max(size, 1), context.temp_allocator)
  STEP :: 8
  for &color, layer in colors {
    count: f32
    for y := 0; y < size; y += STEP {
      for x := 0; x < size; x += STEP {
        pixel := tiles.pixels[(layer * size + y) * size + x]
        color += [3]f32{f32(pixel.r), f32(pixel.g), f32(pixel.b)} / 255
        count += 1
      }
    }
    color /= max(count, 1)
  }
  return colors
}

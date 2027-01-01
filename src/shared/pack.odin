package shared

import "core:mem"
import "core:slice"

PACK_MAGIC :: [4]u8{'P', 'I', 'X', '4'}
PART_MAGIC :: [4]u8{'P', 'R', 'T', '4'}
PACK_NAME :: 32
NO_LAYER :: 255
TONE_LIMIT :: 2
TONE_BITS :: 10
POSE_STEPS :: 1 << 14 - 1
FIGURE_BONES :: 20
BONE_ROWS :: 3
FIGURE_POSES :: "figure_poses"

Model_Part :: enum u8 {
  Camp,
  Tinker,
  Keeper,
  Fight,
  Cat,
  North,
  East,
  South,
  Cemetery,
  Ghost,
  Drifter,
  Diver,
  Lamplighter,
  Courier,
  Peddler,
  Beggar,
  Sounder,
  Doorman,
  Wardrobe,
}

Model_Parts :: bit_set[Model_Part]

Pack_Header :: struct #packed {
  magic:     [4]u8,
  materials: u32le,
  parts:     u32le,
  meshes:    u32le,
  nodes:     u32le,
  vertices:  u32le,
  indices:   u32le,
}

Pack_Mesh :: struct #packed {
  name:         [PACK_NAME]u8,
  first_index:  u32le,
  index_count:  u32le,
  first_vertex: u32le,
  vertex_count: u32le,
  frames:       u32le,
  part:         u32le,
  low:          [3]f32le,
  high:         [3]f32le,
}

Pack_Node :: struct #packed {
  name: [PACK_NAME]u8,
  mesh: i32le,
  rows: [3][4]f32le,
}

Pack_Vertex :: struct #packed {
  position: [3]f32le,
  normal:   [4]i8,
  uv:       [2]f32le,
  tone:     u32le,
  material: u8,
  glow:     u8,
  bend:     u8,
  spare:    u8,
}

Pack_Look :: struct #packed {
  uv:       [2]f32le,
  tone:     u32le,
  material: u8,
  glow:     u8,
  bend:     u8,
  spare:    u8,
}

#assert(size_of(Pack_Vertex) == 32)
#assert(size_of(Pack_Look) == 16)

Pack :: struct {
  materials: [][PACK_NAME]u8,
  meshes:    []Pack_Mesh,
  nodes:     []Pack_Node,
  vertices:  int,
  indices:   int,
}

Pack_Range :: struct {
  first_vertex: int,
  vertices:     int,
  first_index:  int,
  indices:      int,
}

@(private = "file")
Moving_Head :: struct #packed {
  count: u32le,
  low:   [2]f32le,
  high:  [2]f32le,
}

pack_open :: proc(bytes: []u8) -> (pack: Pack, ok: bool) {
  if len(bytes) < size_of(Pack_Header) {
    return {}, false
  }
  header := (^Pack_Header)(raw_data(bytes))^
  if header.magic != PACK_MAGIC || header.parts != len(Model_Part) {
    return {}, false
  }
  if header.materials > MAX_MATERIALS {
    return {}, false
  }
  rest := bytes[size_of(Pack_Header):]
  materials := take(&rest, int(header.materials) * PACK_NAME) or_return
  take(&rest, len(Model_Part) * PACK_NAME) or_return
  meshes := take(&rest, int(header.meshes) * size_of(Pack_Mesh)) or_return
  nodes := take(&rest, int(header.nodes) * size_of(Pack_Node)) or_return
  return {
      materials = slice.reinterpret([][PACK_NAME]u8, materials),
      meshes = slice.reinterpret([]Pack_Mesh, meshes),
      nodes = slice.reinterpret([]Pack_Node, nodes),
      vertices = int(header.vertices),
      indices = int(header.indices),
    },
    len(rest) == 0
}

pack_part_name :: proc(bytes: []u8, part: Model_Part) -> string {
  header := (^Pack_Header)(raw_data(bytes))
  names := bytes[size_of(Pack_Header) + int(header.materials) * PACK_NAME:]
  return pack_text((^[PACK_NAME]u8)(raw_data(names[int(part) * PACK_NAME:])))
}

pack_range :: proc(pack: ^Pack, part: Model_Part) -> (range: Pack_Range) {
  for &mesh in pack.meshes {
    if int(mesh.part) != int(part) {
      continue
    }
    if range == {} {
      range.first_vertex = int(mesh.first_vertex)
      range.first_index = int(mesh.first_index)
    }
    range.vertices = int(mesh.first_vertex + mesh.vertex_count) - range.first_vertex
    range.indices = int(mesh.first_index + mesh.index_count) - range.first_index
  }
  return range
}

part_open :: proc(
  pack: ^Pack,
  part: Model_Part,
  bytes: []u8,
  vertices: []Pack_Vertex,
  indices: []u32le,
) -> bool {
  range := pack_range(pack, part)
  if len(vertices) != range.vertices || len(indices) != range.indices {
    return false
  }
  if len(bytes) < size_of(PART_MAGIC) || (^[4]u8)(raw_data(bytes))^ != PART_MAGIC {
    return false
  }
  rest := bytes[size_of(PART_MAGIC):]
  for &mesh, index in pack.meshes {
    if int(mesh.part) != int(part) || mesh.frames == 0 {
      continue
    }
    count, frames := int(mesh.vertex_count), int(mesh.frames)
    if index + frames > len(pack.meshes) {
      return false
    }
    triangles := take(&rest, int(mesh.index_count) * size_of(u16le)) or_return
    corners := indices[int(mesh.first_index) - range.first_index:][:mesh.index_count]
    for corner, place in slice.reinterpret([]u16le, triangles) {
      if int(corner) >= count {
        return false
      }
      corners[place] = u32le(corner)
    }
    made := vertices[int(mesh.first_vertex) - range.first_vertex:][:count * frames]
    if frames == 1 {
      columns_open(&rest, made) or_return
    } else {
      clip_open(&rest, made, pack.meshes[index:][:frames], count) or_return
    }
  }
  return len(rest) == 0
}

@(private = "file")
columns_open :: proc(rest: ^[]u8, made: []$Row) -> bool {
  WORDS :: size_of(Row) / size_of(u32)
  columns := slice.reinterpret([]u32le, take(rest, len(made) * size_of(Row)) or_return)
  rows := slice.reinterpret([][WORDS]u32le, made)
  for word in 0 ..< WORDS {
    column := columns[word * len(made):][:len(made)]
    for value, index in column {
      rows[index][word] = value
    }
  }
  return true
}

@(private = "file")
clip_open :: proc(rest: ^[]u8, made: []Pack_Vertex, meshes: []Pack_Mesh, count: int) -> bool {
  frames := len(meshes)
  looks := slice.reinterpret([]Pack_Look, take(rest, count * size_of(Pack_Look)) or_return)
  columns := slice.reinterpret([]u32le, slice.to_bytes(looks))
  for index in 0 ..< count {
    words: [4]u32le
    for &word, column in words {
      word = columns[column * count + index]
    }
    look := transmute(Pack_Look)words
    for frame in 0 ..< frames {
      made[frame * count + index] = {
        uv       = look.uv,
        tone     = look.tone,
        material = look.material,
        glow     = look.glow,
        bend     = look.bend,
      }
    }
  }
  head := (^Moving_Head)(raw_data(take(rest, size_of(Moving_Head)) or_return))^
  moving := slice.reinterpret([]u16le, take(rest, int(head.count) * size_of(u16le)) or_return)
  for index in moving {
    if int(index) >= count {
      return false
    }
  }
  for axis in 0 ..< 2 {
    planes := take(rest, 2 * frames * len(moving)) or_return
    low, step := pose_scale(head.low[axis], head.high[axis])
    start: u16
    for index, column in moving {
      start += plane_move(planes, column)
      place := start
      for frame in 0 ..< frames {
        if frame > 0 {
          place += plane_move(planes, frame * len(moving) + column)
        }
        made[frame * count + int(index)].uv[axis] = f32le(low + f32(place) * step)
      }
    }
  }
  for axis in 0 ..< 3 {
    planes := take(rest, 2 * frames * count) or_return
    lowest, highest := meshes[0].low[axis], meshes[0].high[axis]
    for &mesh in meshes {
      lowest, highest = min(lowest, mesh.low[axis]), max(highest, mesh.high[axis])
    }
    low, step := pose_scale(lowest, highest)
    start: u16
    for index in 0 ..< count {
      start += plane_move(planes, index)
      place := start
      for frame in 0 ..< frames {
        if frame > 0 {
          place += plane_move(planes, frame * count + index)
        }
        made[frame * count + index].position[axis] = f32le(low + f32(place) * step)
      }
    }
  }
  for axis in 0 ..< 3 {
    moves := slice.reinterpret([]i8, take(rest, frames * count) or_return)
    for index in 0 ..< count {
      value: i8
      for frame in 0 ..< frames {
        value += moves[frame * count + index]
        made[frame * count + index].normal[axis] = value
      }
    }
  }
  return true
}

@(private = "file")
pose_scale :: proc(low, high: f32le) -> (start, step: f32) {
  return f32(low), (f32(high) - f32(low)) / POSE_STEPS
}

@(private = "file")
plane_move :: #force_inline proc(planes: []u8, index: int) -> u16 {
  folded := u16(planes[index]) | u16(planes[len(planes) / 2 + index]) << 8
  return folded >> 1 ~ -(folded & 1)
}

pack_text :: proc(name: ^[PACK_NAME]u8) -> string {
  length := 0
  for length < PACK_NAME && name[length] != 0 {
    length += 1
  }
  return string(name[:length])
}

pack_tone :: proc(vertex: ^Pack_Vertex) -> (tone: [3]f32) {
  STEPS :: 1 << TONE_BITS - 1
  for &part, axis in tone {
    part = f32(u32(vertex.tone) >> uint(axis * TONE_BITS) & STEPS) * TONE_LIMIT / STEPS
  }
  return tone
}

pack_poses :: proc(
  pack: ^Pack,
  vertices: []Pack_Vertex,
  rows: [][4]f32,
) -> (
  size: [2]int,
  ok: bool,
) {
  WIDTH :: FIGURE_BONES * BONE_ROWS
  if len(vertices) == 0 || len(vertices) % WIDTH != 0 || len(rows) != len(vertices) {
    return {}, false
  }
  for &vertex, index in vertices {
    for axis in 0 ..< 3 {
      rows[index][axis] = f32(vertex.position[axis])
    }
    rows[index].w = f32(vertex.uv.x)
  }
  return {WIDTH, len(vertices) / WIDTH}, true
}

pack_mesh :: proc(pack: ^Pack, name: string) -> (index: int, ok: bool) {
  for &mesh, position in pack.meshes {
    if pack_text(&mesh.name) == name {
      return position, true
    }
  }
  return 0, false
}

pack_node :: proc(pack: ^Pack, name: string) -> (index: int, ok: bool) {
  for &node, position in pack.nodes {
    if pack_text(&node.name) == name {
      return position, true
    }
  }
  return 0, false
}

pack_rows :: proc(node: ^Pack_Node) -> (rows: [3][4]f32) {
  for row, index in node.rows {
    for value, column in row {
      rows[index][column] = f32(value)
    }
  }
  return rows
}

@(private = "file")
take :: proc(rest: ^[]u8, size: int) -> (part: []u8, ok: bool) {
  if size < 0 || size > len(rest) {
    return nil, false
  }
  part = mem.slice_ptr(raw_data(rest^), size)
  rest^ = rest[size:]
  return part, true
}

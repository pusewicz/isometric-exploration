package shared

import "core:mem"
import "core:slice"

PACK_MAGIC :: [4]u8{'P', 'I', 'X', '2'}
PACK_NAME :: 32
NO_LAYER :: 255

Pack_Header :: struct #packed {
  magic:    [4]u8,
  meshes:   u32le,
  nodes:    u32le,
  vertices: u32le,
  indices:  u32le,
}

Pack_Mesh :: struct #packed {
  name:         [PACK_NAME]u8,
  first_index:  u32le,
  index_count:  u32le,
  first_vertex: u32le,
  frames:       u32le,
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
  color:    [4]u8,
  layer:    u8,
  kind:     u8,
  glow:     u8,
  bend:     u8,
}

#assert(size_of(Pack_Vertex) == 32)

Pack :: struct {
  meshes:   []Pack_Mesh,
  nodes:    []Pack_Node,
  vertices: []Pack_Vertex,
  indices:  []u8,
}

pack_open :: proc(bytes: []u8) -> (pack: Pack, ok: bool) {
  if len(bytes) < size_of(Pack_Header) {
    return {}, false
  }
  header := (^Pack_Header)(raw_data(bytes))^
  if header.magic != PACK_MAGIC {
    return {}, false
  }
  rest := bytes[size_of(Pack_Header):]
  meshes := take(&rest, int(header.meshes) * size_of(Pack_Mesh)) or_return
  nodes := take(&rest, int(header.nodes) * size_of(Pack_Node)) or_return
  vertices := take(&rest, int(header.vertices) * size_of(Pack_Vertex)) or_return
  indices := take(&rest, int(header.indices) * size_of(u32le)) or_return
  return {
      meshes = slice.reinterpret([]Pack_Mesh, meshes),
      nodes = slice.reinterpret([]Pack_Node, nodes),
      vertices = slice.reinterpret([]Pack_Vertex, vertices),
      indices = indices,
    },
    len(rest) == 0
}

pack_text :: proc(name: ^[PACK_NAME]u8) -> string {
  length := 0
  for length < PACK_NAME && name[length] != 0 {
    length += 1
  }
  return string(name[:length])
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

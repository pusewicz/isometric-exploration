package gpu

import sdl "vendor:sdl3"

Ray_Filter :: enum {
  Nearest,
  Smooth,
  Repeat,
}

Ray_Name :: struct {
  name:   string,
  filter: Ray_Filter,
}

Ray_Mesh :: struct {
  first_index:  u32,
  index_count:  u32,
  first_vertex: u32,
  solid:        bool,
}

Ray_Thing :: struct {
  rows:  [3][4]f32,
  mask:  u32,
  mesh:  u32,
  bent:  int,
  place: int,
}

Ray_Build :: struct {
  models:   ^Ray_Models,
  things:   []Ray_Thing,
  data:     []u8,
  frame:    []u8,
  bend:     ^Ray_Pipeline,
  bent:     int,
  vertices: int,
}

Ray_Model_Info :: struct {
  vertices: []u8,
  stride:   int,
  indices:  []u8,
  meshes:   []Ray_Mesh,
}

Ray_Dispatch :: struct {
  frame:    []u8,
  textures: []^sdl.GPUTexture,
  output:   ^sdl.GPUTexture,
  threads:  [2]int,
}

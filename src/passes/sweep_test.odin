#+build !js
package passes

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:testing"

import "../shared"

@(private = "file")
LIST :: #load("../../assets/scenes/camp/models/index.pack")
@(private = "file")
CAMP :: #load("../../assets/scenes/camp/models/camp.pack")
@(private = "file")
PLAN_SHADER :: #load("shaders/plan.slang", string)
@(private = "file")
SWEEP_SHADER :: #load("shaders/sweep.comp.slang", string)

@(private = "file")
cell_of :: proc(cells: []Plan_Cell, at: [2]f32) -> Plan_Cell {
  x := int(at.x / PLAN_CELL) + PLAN_MIDDLE.x
  y := int(at.y / PLAN_CELL) + PLAN_MIDDLE.y
  return cells[y * PLAN_SIZE.x + x]
}

@(private = "file")
way_is_open :: proc(cells: []Plan_Cell, from, to: [2]f32) -> bool {
  STEPS :: 200
  for step in 0 ..= STEPS {
    if cell_of(cells, from + (to - from) * f32(step) / STEPS).opacity >= 1 {
      return false
    }
  }
  return true
}

@(test)
plan_has_the_walls_of_the_shop :: proc(t: ^testing.T) {
  pack, opened := shared.pack_open(LIST)
  testing.expect(t, opened)
  range := shared.pack_range(&pack, .Camp)
  vertices := make([]shared.Pack_Vertex, range.vertices)
  defer delete(vertices)
  indices := make([]u32le, range.indices)
  defer delete(indices)
  testing.expect(t, shared.part_open(&pack, .Camp, CAMP, vertices, indices))
  cells := make([]Plan_Cell, PLAN_SIZE.x * PLAN_SIZE.y)
  defer delete(cells)
  plan := Plan {
    cells = cells,
  }
  plan_fill(&plan, &pack, .Camp, vertices, indices, nil)
  lamp := place_named(&pack, "mark_shop_lamp")
  fire := place_named(&pack, "mark_fire")
  testing.expect(t, cell_of(cells, lamp).covered)
  testing.expect(t, !cell_of(cells, fire).covered)
  closed := 0
  ways := [?][2]f32{{8, 0}, {-8, 0}, {0, 8}, {0, -8}}
  for way in ways {
    closed += 0 if way_is_open(cells, lamp, lamp + way) else 1
  }
  testing.expect(t, closed >= 3)
}

@(private = "file")
place_named :: proc(pack: ^shared.Pack, name: string) -> [2]f32 {
  index, found := shared.pack_node(pack, name)
  assert(found)
  rows := shared.pack_rows(&pack.nodes[index])
  return {rows[0].w, rows[2].w}
}

@(test)
shader_and_pass_have_the_same_numbers :: proc(t: ^testing.T) {
  numbers := [?]string {
    fmt.tprintf(" CELLS = %d;", SWEEP_CELLS),
    fmt.tprintf(" SIDES = %d;", SWEEP_SIDES),
    fmt.tprintf(" WAYS = %d;", SWEEP_WAYS),
  }
  for number in numbers {
    testing.expect(t, strings.contains(PLAN_SHADER, number), number)
  }
  threads := fmt.tprintf("numthreads(%d, 1, 1)", SWEEP_CELLS)
  testing.expect(t, strings.contains(SWEEP_SHADER, threads))
}

@(test)
sweep_starts_on_a_whole_cell :: proc(t: ^testing.T) {
  stage := new(shared.Stage)
  defer free(stage)
  shared.stage_clear(stage)
  stage.sweep = {
    power = 1,
    reach = 5,
  }
  data := new(Frame_Data)
  defer free(data)
  corners: [2][2]f32
  for &corner, index in corners {
    stage.center = {3 + 0.01 * f32(index), 5}
    frame_data(data, stage, shared.stage_grid({1280, 720}, .Fine), {1280, 720}, SHADOW_SIZE)
    corner = data.sweep.xy
  }
  testing.expect(t, slice.equal(corners[0][:], corners[1][:]))
}

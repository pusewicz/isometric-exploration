#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
AREAS :: shared.Model_Parts{.North, .East, .South, .Cemetery}

@(private = "file")
part_missing :: proc(fixture: ^Fixture, part: shared.Model_Part) {
  fixture.scenes[.Camp].loaded -= {part}
  fixture_update(fixture)
}

@(test)
each_part_has_the_name_and_the_order_of_the_list :: proc(t: ^testing.T) {
  assets := scene_assets()
  names := [shared.Model_Part]string {
    .Camp        = "camp",
    .Tinker      = "tinker",
    .Keeper      = "keeper",
    .Fight       = "fight",
    .Cat         = "cat",
    .North       = "north",
    .East        = "east",
    .South       = "south",
    .Cemetery    = "cemetery",
    .Ghost       = "ghost",
    .Drifter     = "drifter",
    .Diver       = "diver",
    .Lamplighter = "lamplighter",
    .Courier     = "courier",
    .Peddler     = "peddler",
    .Beggar      = "beggar",
    .Sounder     = "sounder",
    .Doorman     = "doorman",
    .Wardrobe    = "wardrobe",
  }
  for name, part in names {
    testing.expect_value(t, shared.pack_part_name(assets[.Camp].models, part), name)
  }
}

@(test)
the_game_waits_only_for_the_parts_that_it_needs :: proc(t: ^testing.T) {
  for part in shared.Model_Part {
    fixture := fixture_create()
    defer free(fixture)
    part_missing(fixture, part)
    waits := part in shared.Model_Parts{.Camp, .Drifter}
    testing.expectf(t, fixture.frame.stage.waiting == waits, "%v: waits is not %v", part, waits)
  }
}

@(test)
a_fight_waits_for_its_part :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  part_missing(fixture, .Fight)
  testing.expect(t, fixture.frame.stage.waiting)
}

@(test)
another_character_waits_for_its_own_part :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.actors[game.PLAYER].character = .Diver
  part_missing(fixture, .Drifter)
  testing.expect(t, !fixture.frame.stage.waiting)
  part_missing(fixture, .Diver)
  testing.expect(t, fixture.frame.stage.waiting)
}

@(test)
the_game_waits_for_an_area_only_when_the_camera_is_there :: proc(t: ^testing.T) {
  yard := (game.hex_place(game.LEVEL_YARD_LOW) + game.hex_place(game.LEVEL_YARD_HIGH)) / 2
  places := #partial [shared.Model_Part][2]f32 {
    .North    = area_place("mark_hand") - {8, 0},
    .East     = game.hex_place(game.LEVEL_BUNKER),
    .South    = game.hex_place(game.LEVEL_HIGHWAY),
    .Cemetery = yard,
  }
  for part in ([?]shared.Model_Part{.North, .East, .South, .Cemetery}) {
    fixture := fixture_create()
    defer free(fixture)
    fixture.scenes[.Camp].loaded -= AREAS
    fixture.rules.camera.value = places[part]
    fixture_update(fixture)
    testing.expect(t, fixture.frame.stage.waiting)
    testing.expect_value(t, fixture.frame.stage.needed & AREAS, shared.Model_Parts{part})
  }
}

@(test)
a_damaged_part_is_refused :: proc(t: ^testing.T) {
  assets := scene_assets()
  pack, opened := shared.pack_open(assets[.Camp].models)
  testing.expect(t, opened)
  bytes := assets[.Camp].parts[.Cat]
  range := shared.pack_range(&pack, .Cat)
  vertices := make([]shared.Pack_Vertex, range.vertices)
  defer delete(vertices)
  indices := make([]u32le, range.indices)
  defer delete(indices)
  testing.expect(t, shared.part_open(&pack, .Cat, bytes, vertices, indices))
  for size in ([?]int{0, 3, 4, 1000, len(bytes) / 2, len(bytes) - 1}) {
    testing.expect(t, !shared.part_open(&pack, .Cat, bytes[:size], vertices, indices))
  }
  testing.expect(t, !shared.part_open(&pack, .Ghost, bytes, vertices, indices))
}

@(test)
the_poses_stay_in_their_boxes :: proc(t: ^testing.T) {
  shapes := shapes_create(t)
  defer shapes_delete(shapes)
  for &mesh in shapes.pack.meshes {
    low, high := [3]f32{1e9, 1e9, 1e9}, [3]f32{-1e9, -1e9, -1e9}
    for &vertex in shapes.vertices[mesh.first_vertex:][:mesh.vertex_count] {
      for axis in 0 ..< 3 {
        low[axis] = min(low[axis], f32(vertex.position[axis]))
        high[axis] = max(high[axis], f32(vertex.position[axis]))
      }
    }
    for axis in 0 ..< 3 {
      wrong := max(abs(low[axis] - f32(mesh.low[axis])), abs(high[axis] - f32(mesh.high[axis])))
      testing.expectf(t, wrong < 0.0002, "%s is %.5f away", shared.pack_text(&mesh.name), wrong)
    }
  }
}

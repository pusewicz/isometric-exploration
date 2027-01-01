#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
posed :: proc(vertex: ^shared.Pack_Vertex, rows: [][4]f32, pose: int) -> (place: [3]f32) {
  low, high := uint(vertex.spare), uint(vertex.normal[3])
  bones := [2]uint{low & 31, low >> 5 | (high & 3) << 3}
  share := f32(high >> 2) / 62
  rest := [4]f32{f32(vertex.position.x), f32(vertex.position.y), f32(vertex.position.z), 1}
  for axis in 0 ..< 3 {
    first := rows[(pose * shared.FIGURE_BONES + int(bones[0])) * shared.BONE_ROWS + axis]
    second := rows[(pose * shared.FIGURE_BONES + int(bones[1])) * shared.BONE_ROWS + axis]
    place[axis] = linalg.dot(linalg.lerp(first, second, share), rest)
  }
  return place
}

@(private = "file")
posed_instances :: proc(fixture: ^Fixture) -> (figures, outlines: int) {
  for instance in fixture.frame.stage.instances {
    if .Posed in instance.flags {
      figures += 1 if .Outlined not_in instance.flags else 0
      outlines += 1 if .Outlined in instance.flags else 0
    }
  }
  return figures, outlines
}

@(test)
an_outfit_has_one_piece_for_each_slot :: proc(t: ^testing.T) {
  for pieces, outfit in OUTFITS {
    used: bit_set[Slot]
    for piece in pieces {
      slot := PIECE_SLOTS[piece]
      testing.expectf(t, slot not_in used, "%v has two pieces for %v", outfit, slot)
      used += {slot}
    }
  }
}

@(test)
a_coat_hides_the_arms_under_it :: proc(t: ^testing.T) {
  seen := pieces_seen(OUTFITS[.Lookout])
  testing.expect(t, .Oilskin_Coat in seen)
  testing.expect(t, .Arms_Dark not_in seen)
  testing.expect(t, .Arms_Dark in pieces_seen(OUTFITS[.Worker]))
}

@(test)
the_pose_clips_are_as_long_as_those_of_the_drifter :: proc(t: ^testing.T) {
  assets := scene_assets()
  pack, opened := shared.pack_open(assets[.Camp].models)
  testing.expect(t, opened)
  for activity in ([?]game.Activity{.Stand, .Fidget, .Walk, .Use, .Shoot, .Reload, .Hurt, .Fall, .Run}) {
    for armed in ([?]bool{false, true}) {
      buffer: [shared.PACK_NAME]u8
      name := actor_mesh(buffer[:], game.PLAYER, .Drifter, activity, armed)
      index, found := shared.pack_mesh(&pack, name)
      testing.expect(t, found)
      clip := name[len("drifter_"):]
      frames := int(pack.meshes[index].frames)
      first, known := pose_row(clip, 0)
      last, _ := pose_row(clip, frames - 1)
      again, _ := pose_row(clip, frames)
      testing.expectf(t, known, "There are no poses for %s", clip)
      testing.expect_value(t, last - first, frames - 1)
      testing.expect_value(t, again, first)
    }
  }
}

@(test)
each_piece_stays_on_the_body_in_all_poses :: proc(t: ^testing.T) {
  shapes := shapes_create(t)
  defer shapes_delete(shapes)
  index, found := shared.pack_mesh(&shapes.pack, shared.FIGURE_POSES)
  testing.expect(t, found)
  mesh := &shapes.pack.meshes[index]
  rows := make([][4]f32, int(mesh.vertex_count))
  defer delete(rows)
  source := shapes.vertices[mesh.first_vertex:][:mesh.vertex_count]
  size, opened := shared.pack_poses(&shapes.pack, source, rows)
  testing.expect(t, opened)
  last := POSE_CLIPS[len(POSE_CLIPS) - 1]
  testing.expect_value(t, size.y, last.first + last.frames)
  for name, piece in PIECE_MESHES {
    place, known := shared.pack_mesh(&shapes.pack, name)
    testing.expectf(t, known, "The pack has no %s", name)
    shape := &shapes.pack.meshes[place]
    testing.expect_value(t, shared.Model_Part(shape.part), shared.Model_Part.Wardrobe)
    for pose in 0 ..< size.y {
      low, high: f32 = 1e9, -1e9
      far: f32
      for &vertex in shapes.vertices[shape.first_vertex:][:shape.vertex_count] {
        at := posed(&vertex, rows, pose)
        low, high = min(low, at.y), max(high, at.y)
        far = max(far, linalg.length(at.xz))
      }
      on_body := low > -0.25 && high < 3.0 && far < 2.6
      testing.expectf(
        t,
        on_body,
        "%v in pose %d: %.2f to %.2f, %.2f away",
        piece,
        pose,
        low,
        high,
        far,
      )
    }
  }
}

@(test)
the_player_wears_an_outfit_only_on_request :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  figures, outlines := posed_instances(fixture)
  testing.expect_value(t, figures + outlines, 0)
  fixture.rules.outfit = .Guard
  fixture_update(fixture)
  figures, outlines = posed_instances(fixture)
  testing.expect_value(t, figures, card(pieces_seen(OUTFITS[.Guard])))
  testing.expect_value(t, outlines, figures)
}

@(test)
the_panel_dresses_the_player_when_the_clothes_are_there :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  tweaks := new(shared.Tweaks)
  defer free(tweaks)
  input := shared.View_Input {
    seconds = 1.0 / 60,
    tweaks  = tweaks,
  }
  shared.tweaks_set(tweaks, shared.knob_key("Wardrobe", "Outfit"), f32(game.Outfit.Worker))
  fixture.scenes[.Camp].loaded -= {.Wardrobe}
  fixture_update(fixture, input)
  figures, _ := posed_instances(fixture)
  testing.expect_value(t, figures, 0)
  testing.expect(t, .Wardrobe in fixture.frame.stage.wanted)
  fixture.scenes[.Camp].loaded += {.Wardrobe}
  fixture_update(fixture, input)
  figures, _ = posed_instances(fixture)
  testing.expect_value(t, figures, card(pieces_seen(OUTFITS[.Worker])))
}

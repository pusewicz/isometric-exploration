#+build !freestanding
#+build !js
package view

import "core:testing"

import "../../build/materials"
import "../shared"

@(test)
a_material_in_the_panel_changes_only_itself :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  tweaks := new(shared.Tweaks)
  defer free(tweaks)
  input := shared.View_Input {
    seconds = 1.0 / 60,
    tweaks  = tweaks,
  }
  fixture_update(fixture, input)
  before := fixture.frame.stage.materials
  shared.tweaks_set(tweaks, shared.knob_key("grave", "Red"), 200)
  shared.tweaks_set(tweaks, shared.knob_key("grave", "Texture"), 0)
  fixture_update(fixture, input)
  pack, opened := shared.pack_open(fixture.scenes[.Camp].models)
  testing.expect(t, opened)
  for &name, index in pack.materials {
    expected := before[index]
    if shared.pack_text(&name) == "grave" {
      expected.x = expected.x & 0xffffff00 | 200
      expected.y |= shared.NO_LAYER
    }
    testing.expect_value(t, fixture.frame.stage.materials[index], expected)
  }
}

@(test)
the_panel_starts_with_the_values_of_the_file :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  tweaks := new(shared.Tweaks)
  defer free(tweaks)
  input := shared.View_Input {
    seconds = 1.0 / 60,
    tweaks  = tweaks,
  }
  fixture_update(fixture, input)
  before := fixture.frame.stage.materials
  for index in 1 ..= len(materials.MATERIALS) {
    shared.tweaks_set(tweaks, shared.knob_key("Materials", "Number"), f32(index))
    fixture_update(fixture, input)
    testing.expect_value(t, fixture.frame.stage.materials, before)
    last := fixture.frame.knobs[len(fixture.frame.knobs) - 1]
    testing.expect(t, len(fixture.frame.knobs) < shared.MAX_KNOBS)
    testing.expect(t, last.value <= last.high)
  }
}

@(test)
each_vertex_has_a_material_of_the_file :: proc(t: ^testing.T) {
  assets := scene_assets()
  pack, opened := shared.pack_open(assets[.Camp].models)
  testing.expect(t, opened)
  used: [shared.MAX_MATERIALS]bool
  for vertex in pack.vertices {
    used[vertex.material] = true
  }
  for is_used, index in used {
    if !is_used {
      continue
    }
    testing.expect(t, index < len(pack.materials))
    name := shared.pack_text(&pack.materials[index])
    _, found := shared.material_named(assets[.Camp].materials, name)
    testing.expectf(t, found, "materials.txt has no %s", name)
  }
}

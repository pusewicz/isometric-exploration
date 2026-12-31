#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
node_opens :: proc(fixture: ^Fixture, name: string) -> bool {
  c := Context {
    stage = &fixture.frame.stage,
  }
  c.pack, _ = shared.pack_open(SCENE_ASSETS[.Camp].models)
  index, _ := shared.pack_node(&c.pack, name)
  node := &c.pack.nodes[index]
  rows := shared.pack_rows(node)
  for instance in fixture.frame.stage.instances {
    if instance.mesh == u32(node.mesh) && instance.rows == rows {
      return .Cut in instance.flags
    }
  }
  return false
}

@(test)
only_things_above_a_person_open :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  for name in ([?]string{"tall_tank", "tall_bell", "tall_monolith_0", "wall_front", "roof_main"}) {
    testing.expectf(t, node_opens(fixture, name), "%s must open", name)
  }
  for name in ([?]string{"tall_counter", "tall_table", "tall_shop_crates", "prop_pile_a"}) {
    testing.expectf(t, !node_opens(fixture, name), "%s must stay solid", name)
  }
}

@(test)
only_the_player_has_an_outline :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  outlined := 0
  for instance in fixture.frame.stage.instances {
    if .Outlined in instance.flags {
      outlined += 1
      testing.expect_value(t, int(instance.id), FIRST_ACTOR_ID + int(game.PLAYER))
    }
  }
  testing.expect_value(t, outlined, 1)
}

#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:strings"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
count_at :: proc(fixture: ^Fixture, place: [2]f32) -> int {
  fixture.rules.camera.value = place
  fixture_update(fixture)
  return len(fixture.frame.stage.instances)
}

@(test)
mountains_are_drawn_only_when_they_are_near :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  west := count_at(fixture, {-16, 2})
  east := count_at(fixture, game.hex_place(game.LEVEL_BUNKER))
  testing.expectf(t, west < east - 60, "west %v, bunker %v", west, east)
}

@(test)
the_highway_is_drawn_only_when_it_is_near :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  assets := SCENE_ASSETS
  pack, _ := shared.pack_open(assets[.Camp].models)
  for place, index in ([?][2]f32{{0, -30}, game.hex_place(game.LEVEL_HIGHWAY)}) {
    _ = count_at(fixture, place)
    count := 0
    for &instance in fixture.frame.stage.instances {
      count += int(shared.Model_Part(pack.meshes[instance.mesh].part) == .South)
    }
    testing.expectf(t, (count > 0) == (index == 1), "%v models at %v", count, place)
  }
}

@(test)
mountains_keep_the_morning_sun_on_the_camp :: proc(t: ^testing.T) {
  LONGEST :: 14.01
  assets := SCENE_ASSETS
  pack, _ := shared.pack_open(assets[.Camp].models)
  fixture := fixture_create()
  defer free(fixture)
  casters := 0
  for hour in 6 ..= 12 {
    game.time_set(&fixture.rules, hour * game.HOUR_TICKS)
    _ = count_at(fixture, {16, 2})
    stage := &fixture.frame.stage
    if stage.sun.x <= 0 {
      continue
    }
    for &instance in stage.instances {
      mesh := &pack.meshes[instance.mesh]
      if .No_Shadow in instance.flags ||
         !strings.has_prefix(shared.pack_text(&mesh.name), "yonder") {
        continue
      }
      casters += 1
      length := box_top(instance.rows, mesh) * linalg.length(stage.sun.xz) / stage.sun.y
      testing.expectf(t, length < LONGEST, "%v has a shadow of %v at %v", mesh.name, length, hour)
    }
  }
  testing.expect(t, casters > 0)
}

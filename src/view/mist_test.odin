#+build !js
#+build !freestanding
package view

import "core:math"
import "core:slice"
import "core:strings"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
morning_create :: proc() -> ^Fixture {
  fixture := fixture_create()
  game.time_set(&fixture.rules, game.MOOD_HOURS[.Morning] * game.HOUR_TICKS)
  return fixture
}

@(private = "file")
morning_run :: proc(fixture: ^Fixture, frames, ticks: int, order := shared.NO_ORDER) {
  order := order
  for _ in 0 ..< frames {
    for _ in 0 ..< ticks {
      game.state_step(&fixture.rules, {order = order})
      order = shared.NO_ORDER
    }
    fixture_update(fixture)
  }
}

@(private)
area_place :: proc(name: string) -> [2]f32 {
  assets := SCENE_ASSETS
  pack, opened := shared.pack_open(assets[.Camp].models)
  index, found := shared.pack_node(&pack, name)
  assert(opened && found)
  rows := shared.pack_rows(&pack.nodes[index])
  return {rows[0].w, rows[2].w}
}

@(test)
mist_leaves_the_camp_but_not_the_cemetery_after_the_morning :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for hour, mood in game.MOOD_HOURS {
    game.time_set(&fixture.rules, hour * game.HOUR_TICKS)
    fixture_update(fixture)
    morning := mood == .Morning
    camp := mist_drawn(fixture, "zone_mist_")
    start := fixture.rules.camera.value
    fixture.rules.camera.value = area_place("yard_fog_0")
    fixture_update(fixture)
    yard := mist_drawn(fixture, "yard_fog_")
    fixture.rules.camera.value = start
    testing.expectf(t, (camp > 0.2) == morning, "%v has the wrong mist in the camp", mood)
    testing.expectf(t, yard > 0.2, "%v has no fog in the cemetery", mood)
  }
}

@(private = "file")
mist_drawn :: proc(fixture: ^Fixture, prefix: string) -> (most: f32) {
  assets := SCENE_ASSETS
  pack, _ := shared.pack_open(assets[.Camp].models)
  mist := &fixture.frame.stage.mist
  for &node in pack.nodes {
    name := shared.pack_text(&node.name)
    if strings.has_prefix(name, prefix) {
      cell := (area_place(name) - shared.mist_corner()) / shared.MIST_CELL
      index := int(cell.y) * shared.MIST_COLUMNS + int(cell.x)
      most = max(most, f32(mist.cells[index].r) / 255)
    }
  }
  return most * mist.amount
}

@(test)
mist_lies_in_its_areas_from_the_first_frame :: proc(t: ^testing.T) {
  fixture := morning_create()
  defer free(fixture)
  fixture_update(fixture)
  mist := &fixture.view.mist
  assets := SCENE_ASSETS
  pack, _ := shared.pack_open(assets[.Camp].models)
  for _ in 0 ..< 2 {
    areas := 0
    for &node in pack.nodes {
      name := shared.pack_text(&node.name)
      if !strings.has_prefix(name, "zone_mist_") {
        continue
      }
      areas += 1
      density := mist_at(mist, area_place(name))
      testing.expectf(t, density > 0.4, "%s has only %.2f", name, density)
    }
    testing.expect(t, areas > 0)
    testing.expect(t, mist_at(mist, area_place("mark_fire")) < 0.05)
    testing.expect(t, mist_at(mist, area_place("mark_shop_lamp")) < 0.05)
    morning_run(fixture, 30, 60)
  }
}

@(test)
mist_stays_in_its_limits :: proc(t: ^testing.T) {
  fixture := morning_create()
  defer free(fixture)
  for _ in 0 ..< 120 {
    morning_run(fixture, 1, 60)
    mist := &fixture.view.mist
    for cell in mist.cells[mist.now] {
      if !(cell.density >= 0 && cell.density <= shared.MIST_DENSEST) ||
         math.is_nan(cell.flow.x + cell.flow.y) {
        testing.expectf(t, false, "A cell has %v", cell)
        return
      }
    }
  }
}

@(test)
mist_does_not_depend_on_the_frame_rate :: proc(t: ^testing.T) {
  slow, fast := morning_create(), morning_create()
  defer free(slow)
  defer free(fast)
  fixture_update(slow)
  fixture_update(fast)
  morning_run(slow, 60, 6)
  morning_run(fast, 360, 1)
  testing.expect(t, slice.equal(slow.frame.stage.mist.cells[:], fast.frame.stage.mist.cells[:]))
}

@(test)
a_person_opens_the_mist :: proc(t: ^testing.T) {
  still, walking := morning_create(), morning_create()
  defer free(still)
  defer free(walking)
  goal := game.hex_from_place(area_place("zone_mist_2"))
  fixture_update(still)
  fixture_update(walking)
  morning_run(walking, 1, 1, game.order_of(goal))
  morning_run(still, 1, 1)
  opened: f32
  for _ in 0 ..< 200 {
    morning_run(walking, 1, 6)
    morning_run(still, 1, 6)
    place := game.actor_place(&walking.rules.actors[game.PLAYER])
    opened = max(opened, mist_at(&still.view.mist, place) - mist_at(&walking.view.mist, place))
  }
  testing.expect_value(t, walking.rules.actors[game.PLAYER].hex, goal)
  testing.expectf(t, opened > 0.2, "The mist lost only %.2f", opened)
}

@(test)
a_shot_opens_the_mist_at_each_frame_rate :: proc(t: ^testing.T) {
  still, slow, fast := morning_create(), morning_create(), morning_create()
  defer free(still)
  defer free(slow)
  defer free(fast)
  from := game.hex_from_place(area_place("zone_mist_2"))
  for fixture in ([?]^Fixture{still, slow, fast}) {
    fixture_update(fixture)
  }
  for fixture in ([?]^Fixture{slow, fast}) {
    fixture.rules.fight.shots = 1
    fixture.rules.fight.shot = {
      from   = from,
      target = {from.column + 4, from.row},
      hit    = true,
      tick   = fixture.rules.tick,
    }
  }
  morning_run(still, 2, 6)
  morning_run(slow, 2, 6)
  morning_run(fast, 12, 1)
  testing.expect(t, slice.equal(slow.frame.stage.mist.cells[:], fast.frame.stage.mist.cells[:]))
  place := game.hex_place(from) + {1, 0}
  opened := mist_at(&still.view.mist, place) - mist_at(&slow.view.mist, place)
  testing.expectf(t, opened > 0.2, "The mist lost only %.2f", opened)
}

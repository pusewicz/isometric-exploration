#+build !js
#+build !freestanding
package view

import "core:testing"

import "../game"
import "../shared"

@(private = "file")
Tray :: struct {
  walls: int,
  drops: int,
  drop:  shared.Drop,
}

@(private = "file")
tray_physics :: proc(tray: ^Tray) -> shared.Physics {
  return {
    world = tray,
    start = proc(_: rawptr, _: ^shared.Physics_Scene) {},
    step = proc(_: rawptr, _: ^shared.Physics_Wind, _: f32) {},
    poses = proc(_: rawptr, poses: ^shared.Physics_Poses) {
      poses.hangers = [3]f32{0, -1, 0}
    },
    empty = proc(data: rawptr, _: f32) {
      (^Tray)(data)^ = {}
    },
    block = proc(data: rawptr, _: shared.Spill_Wall) {
      (^Tray)(data).walls += 1
    },
    spill = proc(data: rawptr, drop: shared.Drop) {
      (^Tray)(data).drops += 1
      (^Tray)(data).drop = drop
    },
    fly = proc(data: rawptr, _: f32, spill: ^shared.Spill) {
      tray := (^Tray)(data)
      clear(&spill.flying)
      clear(&spill.landings)
      if tray.drop != {} {
        at := tray.drop.at
        append(&spill.landings, shared.Landing{{at.x, 0, at.z}, {0, 1, 0}, {1, -1, 0}, 0.05})
        tray.drop = {}
      }
    },
  }
}

@(private = "file")
update :: proc(fixture: ^Fixture, tray: ^Tray) {
  fixture_update(fixture, {seconds = 1.0 / 60, physics = tray_physics(tray)})
}

@(private = "file")
stains :: proc(fixture: ^Fixture) -> (count: int) {
  for instance in fixture.frame.stage.instances {
    count += int(.Spilled in instance.flags)
  }
  return count
}

@(private = "file")
reds :: proc(fixture: ^Fixture) -> (count: int) {
  for code in BLOOD_COLORS {
    wanted := [3]u8{u8(code >> 16), u8(code >> 8), u8(code)}
    for color in fixture.frame.stage.palette {
      count += int(color == wanted)
    }
  }
  return count
}

@(private = "file")
shoot :: proc(fixture: ^Fixture, tray: ^Tray, hits: bool) {
  fixture_fight(fixture)
  update(fixture, tray)
  shoot_at_raider(fixture)
  fixture.rules.fight.shot.hit = hits
  fixture.rules.sky.rain = 0
  for _ in 0 ..< shared.TICKS_PER_SECOND {
    update(fixture, tray)
    fixture.rules.tick += 1
  }
}

@(test)
a_hit_spills_blood_and_a_miss_does_not :: proc(t: ^testing.T) {
  for hits in ([2]bool{true, false}) {
    fixture := fixture_create()
    defer free(fixture)
    tray: Tray
    shoot(fixture, &tray, hits)
    testing.expect_value(t, tray.drops > 30, hits)
    testing.expect_value(t, tray.walls > 0, hits)
    testing.expect_value(t, stains(fixture) > 0, hits)
    testing.expect_value(t, reds(fixture), len(BLOOD_COLORS) if hits else 0)
    testing.expect_value(t, len(fixture.frame.stage.palette), shared.MAX_PALETTE)
  }
}

@(test)
rain_washes_the_blood_away_and_time_does_it_slowly :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  tray: Tray
  shoot(fixture, &tray, true)
  spilled := stains(fixture)
  for _ in 0 ..< 6 {
    fixture.rules.tick += 5 * shared.TICKS_PER_SECOND
    update(fixture, &tray)
  }
  testing.expect_value(t, stains(fixture), spilled)
  for _ in 0 ..< 8 {
    fixture.rules.sky.rain = 1
    fixture.rules.tick += 5 * shared.TICKS_PER_SECOND
    update(fixture, &tray)
  }
  testing.expect_value(t, stains(fixture), 0)
  testing.expect_value(t, reds(fixture), 0)
}

@(test)
a_dead_fighter_lies_in_a_pool :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  tray: Tray
  fixture_fight(fixture)
  update(fixture, &tray)
  fixture.rules.actors[.Raider].activity = .Down
  fixture.rules.tick += 1
  update(fixture, &tray)
  testing.expect_value(t, stains(fixture), 1)
  testing.expect_value(t, fixture.view.blood.splats[0].kind, Splat_Kind.Pool)
  game.state_init(&fixture.rules, 1)
  update(fixture, &tray)
  testing.expect_value(t, stains(fixture), 0)
}

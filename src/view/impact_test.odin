#+build !js
#+build !freestanding
package view

import "core:math/linalg"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
debris :: proc(frame: ^shared.Frame) -> (count: int) {
  for instance in frame.stage.instances {
    count += int(instance.id == DEBRIS_ID)
  }
  return count
}

@(test)
a_hit_lands_on_the_target_and_a_miss_does_not :: proc(t: ^testing.T) {
  shot := game.Shot {
    from   = {34, 46},
    target = {29, 46},
    hit    = true,
  }
  target := game.hex_place(shot.target)
  impact := impact_of(&shot, 1)
  testing.expect_value(t, impact.kind, Impact_Kind.Person)
  testing.expect_value(t, impact.at.xz, target)
  shot.hit = false
  for count in 1 ..= 200 {
    impact = impact_of(&shot, count)
    testing.expect_value(t, impact.kind, Impact_Kind.Ground)
    away := linalg.distance(impact.at.xz, target)
    testing.expectf(t, away > 0.9 && away < IMPACT_REACH + 1, "The shot lands %v away", away)
  }
}

@(test)
a_miss_never_lands_behind_a_wall :: proc(t: ^testing.T) {
  kinds: bit_set[Impact_Kind]
  for index in 0 ..< game.COLUMNS * game.ROWS {
    from := game.hex_at(index)
    if !game.level_is_open(from) {
      continue
    }
    for salt in 0 ..< 12 {
      target := game.Hex {
        from.column + i16(random(index, salt) * 16) - 8,
        from.row + i16(random(index, salt + 50) * 16) - 8,
      }
      if target == from || !game.level_is_open(target) || game.hit_chance(from, target) == 0 {
        continue
      }
      shot := game.Shot {
        from   = from,
        target = target,
      }
      impact := impact_of(&shot, index + salt)
      kinds += {impact.kind}
      tall := game.level_is_tall(game.hex_from_place(impact.at.xz))
      if !testing.expectf(t, !tall, "The shot from %v to %v ends in a wall", from, target) {
        return
      }
    }
  }
  testing.expect_value(t, kinds, bit_set[Impact_Kind]{.Ground, .Low, .Wall})
}

@(test)
a_shot_throws_debris_that_goes_away :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  shoot_at_raider(fixture)
  fixture.rules.fight.shot.hit = false
  fixture_update(fixture)
  testing.expect(t, debris(&fixture.frame) > 0)
  fixture.rules.tick += 3 * shared.TICKS_PER_SECOND
  fixture_update(fixture)
  testing.expect_value(t, debris(&fixture.frame), 0)
}

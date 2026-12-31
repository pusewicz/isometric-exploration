#+build !js
package physics

import "core:math"
import "core:math/linalg"
import "core:testing"

import "../../shared"

@(private = "file")
STEPS :: 600

@(private = "file")
scene_create :: proc() -> (scene: shared.Physics_Scene) {
  scene.gravity = 12.3
  append(&scene.hangers, shared.Hanger{{1, 2.73, 3}, 0.35, 0.21})
  for &cloth, index in scene.cloths {
    for &place, point in cloth {
      column, row := point % shared.CLOTH_COLUMNS, point / shared.CLOTH_COLUMNS
      sag := 0.3 * math.sin(math.PI * f32(row) / (shared.CLOTH_ROWS - 1))
      place = {f32(column) * 0.7, 2.4 - sag, f32(row) * 0.7}
      if row == 0 || row == shared.CLOTH_ROWS - 1 {
        scene.fastened[index] += {point}
      }
    }
  }
  return scene
}

@(private = "file")
run :: proc(world: ^World, push: [3]f32) -> (poses: shared.Physics_Poses) {
  scene := scene_create()
  physics := physics_of(world)
  physics.start(physics.world, &scene)
  wind: shared.Physics_Wind
  wind.hangers = push
  for &cloth in wind.cloths {
    cloth = push
  }
  for _ in 0 ..< STEPS {
    physics.step(physics.world, &wind, shared.TICK_SECONDS)
  }
  physics.poses(physics.world, &poses)
  return poses
}

@(test)
the_wind_moves_the_lamps_and_the_cloths :: proc(t: ^testing.T) {
  world: World
  defer physics_destroy(&world)
  calm := run(&world, {})
  testing.expect(t, linalg.distance(calm.hangers[0], [3]f32{0, -1, 0}) < 0.01)
  testing.expect(t, farthest(&calm) < 0.03)
  windy := run(&world, {4, 16, 0})
  testing.expect(t, windy.hangers[0].x > 0.05 && windy.hangers[0].x < 0.5)
  testing.expect(t, farthest(&windy) > 0.05)
  for &cloth, index in windy.cloths {
    for offset, point in cloth {
      if point in world.scene.fastened[index] {
        testing.expect_value(t, offset, [3]f32{})
      }
    }
  }
  testing.expect_value(t, run(&world, {4, 16, 0}), windy)
}

@(private = "file")
farthest :: proc(poses: ^shared.Physics_Poses) -> (length: f32) {
  for &cloth in poses.cloths {
    for offset in cloth {
      length = max(length, linalg.length(offset))
    }
  }
  return length
}

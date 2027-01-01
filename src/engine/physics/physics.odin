package physics

import b3 "box3d:box3d"
import "core:math/linalg"
import "core:sync"

import "../../shared"

@(private = "file")
SUBSTEPS :: 2
@(private = "file")
SETTLE_STEPS :: 240
@(private = "file")
SETTLE_DAMPING :: 6
@(private = "file")
LAMP_DENSITY :: 88
@(private = "file")
LAMP_DAMPING :: 1.2
@(private = "file")
CLOTH_DAMPING :: 1.6
@(private = "file")
CLOTH_RADIUS :: 0.05
@(private = "file")
CLOTH_HERTZ :: 4
@(private = "file")
CLOTH_STRETCH :: 1.03
@(private = "file")
WIND_LIMIT :: 20

@(private = "file")
worlds_lock: sync.Mutex

World :: struct {
  id:      b3.WorldId,
  scene:   shared.Physics_Scene,
  lamps:   [shared.MAX_HANGERS]b3.BodyId,
  shapes:  [shared.MAX_HANGERS]b3.ShapeId,
  cloths:  [shared.CLOTHS][shared.CLOTH_POINTS]b3.BodyId,
  settled: [shared.CLOTHS][shared.CLOTH_POINTS][3]f32,
  pool:    Pool,
}

physics_of :: proc(world: ^World) -> shared.Physics {
  return {
    world,
    physics_start,
    physics_step,
    physics_poses,
    spill_empty,
    spill_block,
    spill_drop,
    spill_fly,
  }
}

physics_destroy :: proc(world: ^World) {
  world_destroy(world.id)
  world_destroy(world.pool.id)
  world^ = {}
}

@(private = "file")
physics_start :: proc(data: rawptr, scene: ^shared.Physics_Scene) {
  world := (^World)(data)
  world_destroy(world.id)
  world.id = {}
  world.scene = scene^
  desc := b3.DefaultWorldDef()
  desc.gravity = {0, -scene.gravity, 0}
  desc.enableSleep = false
  desc.enableContinuous = false
  world.id = world_create(desc)
  for hanger, index in scene.hangers {
    world.lamps[index], world.shapes[index] = lamp_create(world.id, hanger)
  }
  for cloth in 0 ..< shared.CLOTHS {
    cloth_create(world, cloth)
  }
  for _ in 0 ..< SETTLE_STEPS {
    b3.World_Step(world.id, shared.TICK_SECONDS, SUBSTEPS)
  }
  for &bodies, cloth in world.cloths {
    for body, point in bodies {
      world.settled[cloth][point] = b3.Body_GetPosition(body)
      b3.Body_SetLinearDamping(body, CLOTH_DAMPING)
    }
  }
}

@(private)
world_create :: proc(desc: b3.WorldDef) -> b3.WorldId {
  sync.guard(&worlds_lock)
  return b3.CreateWorld(desc)
}

@(private)
world_destroy :: proc(id: b3.WorldId) {
  if id != {} {
    sync.guard(&worlds_lock)
    b3.DestroyWorld(id)
  }
}

@(private = "file")
lamp_create :: proc(world: b3.WorldId, hanger: shared.Hanger) -> (b3.BodyId, b3.ShapeId) {
  anchor := b3.DefaultBodyDef()
  anchor.position = hanger.hook
  hook := b3.CreateBody(world, anchor)
  desc := b3.DefaultBodyDef()
  desc.type = .dynamicBody
  desc.position = hanger.hook - {0, hanger.length, 0}
  desc.linearDamping = LAMP_DAMPING
  desc.angularDamping = LAMP_DAMPING
  lamp := b3.CreateBody(world, desc)
  shape := b3.DefaultShapeDef()
  shape.density = LAMP_DENSITY
  shape.filter.maskBits = 0
  ball := b3.Sphere{{}, hanger.radius}
  created := b3.CreateSphereShape(lamp, shape, &ball)
  joint := b3.DefaultSphericalJointDef()
  joint.bodyIdA = hook
  joint.bodyIdB = lamp
  joint.localFrameB.p = {0, hanger.length, 0}
  _ = b3.CreateSphericalJoint(world, joint)
  return lamp, created
}

@(private = "file")
cloth_create :: proc(world: ^World, cloth: int) {
  places := &world.scene.cloths[cloth]
  bodies := &world.cloths[cloth]
  for place, point in places {
    desc := b3.DefaultBodyDef()
    desc.position = place
    if point not_in world.scene.fastened[cloth] {
      desc.type = .dynamicBody
      desc.linearDamping = SETTLE_DAMPING
    }
    bodies[point] = b3.CreateBody(world.id, desc)
    shape := b3.DefaultShapeDef()
    shape.filter.maskBits = 0
    ball := b3.Sphere{{}, CLOTH_RADIUS}
    _ = b3.CreateSphereShape(bodies[point], shape, &ball)
    b3.Body_SetMassData(bodies[point], {mass = 1, inertia = 0.01})
  }
  ways := [?][2]int{{1, 0}, {0, 1}, {1, 1}, {-1, 1}}
  for row in 0 ..< shared.CLOTH_ROWS {
    for column in 0 ..< shared.CLOTH_COLUMNS {
      for way in ways {
        across, down := column + way.x, row + way.y
        if across < 0 || across >= shared.CLOTH_COLUMNS || down >= shared.CLOTH_ROWS {
          continue
        }
        from := row * shared.CLOTH_COLUMNS + column
        to := down * shared.CLOTH_COLUMNS + across
        if from in world.scene.fastened[cloth] && to in world.scene.fastened[cloth] {
          continue
        }
        thread_create(
          world.id,
          bodies[from],
          bodies[to],
          linalg.distance(places[from], places[to]),
        )
      }
    }
  }
}

@(private = "file")
thread_create :: proc(world: b3.WorldId, from, to: b3.BodyId, length: f32) {
  joint := b3.DefaultDistanceJointDef()
  joint.bodyIdA = from
  joint.bodyIdB = to
  joint.length = length
  joint.enableSpring = true
  joint.hertz = CLOTH_HERTZ
  joint.dampingRatio = 0.5
  joint.enableLimit = true
  joint.minLength = 0
  joint.maxLength = length * CLOTH_STRETCH
  _ = b3.CreateDistanceJoint(world, joint)
}

@(private = "file")
physics_step :: proc(data: rawptr, wind: ^shared.Physics_Wind, seconds: f32) {
  world := (^World)(data)
  for _, index in world.scene.hangers {
    b3.Shape_ApplyWind(world.shapes[index], wind.hangers[index], 1, 0, WIND_LIMIT, true)
  }
  for &bodies, cloth in world.cloths {
    for body, point in bodies {
      if point not_in world.scene.fastened[cloth] {
        b3.Body_ApplyForceToCenter(body, wind.cloths[cloth][point], true)
      }
    }
  }
  b3.World_Step(world.id, seconds, SUBSTEPS)
}

@(private = "file")
physics_poses :: proc(data: rawptr, poses: ^shared.Physics_Poses) {
  world := (^World)(data)
  for hanger, index in world.scene.hangers {
    poses.hangers[index] = linalg.normalize(b3.Body_GetPosition(world.lamps[index]) - hanger.hook)
  }
  for &bodies, cloth in world.cloths {
    for body, point in bodies {
      poses.cloths[cloth][point] = b3.Body_GetPosition(body) - world.settled[cloth][point]
    }
  }
}

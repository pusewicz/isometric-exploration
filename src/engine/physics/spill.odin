package physics

import b3 "box3d:box3d"
import "core:math/linalg"

import "../../shared"

@(private = "file")
SUBSTEPS :: 2
@(private = "file")
LONGEST_FLIGHT :: 4.0
@(private = "file")
DEEPEST :: -2.0
@(private = "file")
DROP_DAMPING :: 0.35
@(private = "file")
DROP_BOUNCE :: 0.32
@(private = "file")
DROP_FRICTION :: 0.5
@(private = "file")
SOFTEST_HIT :: 0.01
@(private = "file")
FLOOR :: [3]f32{400, 1, 400}
@(private = "file")
SOLID :: 1
@(private = "file")
LIQUID :: 2

@(private)
Pool :: struct {
  id:     b3.WorldId,
  flying: [dynamic; shared.MAX_DROPS]Flying,
}

@(private = "file")
Flying :: struct {
  body: b3.BodyId,
  drop: shared.Drop,
  age:  f32,
}

@(private)
spill_empty :: proc(data: rawptr, gravity: f32) {
  pool := &(^World)(data).pool
  world_destroy(pool.id)
  pool^ = {}
  desc := b3.DefaultWorldDef()
  desc.gravity = {0, -gravity, 0}
  desc.enableSleep = false
  desc.enableContinuous = false
  desc.hitEventThreshold = SOFTEST_HIT
  pool.id = world_create(desc)
  box_create(pool, {0, -FLOOR.y, 0}, FLOOR)
}

@(private)
spill_block :: proc(data: rawptr, wall: shared.Spill_Wall) {
  box_create(&(^World)(data).pool, (wall.low + wall.high) / 2, (wall.high - wall.low) / 2)
}

@(private = "file")
box_create :: proc(pool: ^Pool, center, half: [3]f32) {
  desc := b3.DefaultBodyDef()
  desc.position = center
  shape := b3.DefaultShapeDef()
  shape.filter.categoryBits = SOLID
  box := b3.MakeBoxHull(half.x, half.y, half.z)
  _ = b3.CreateHullShape(b3.CreateBody(pool.id, desc), shape, &box.base)
}

@(private)
spill_drop :: proc(data: rawptr, drop: shared.Drop) {
  pool := &(^World)(data).pool
  if len(pool.flying) == cap(pool.flying) {
    return
  }
  desc := b3.DefaultBodyDef()
  desc.type = .dynamicBody
  desc.position = drop.at
  desc.linearVelocity = drop.velocity
  desc.linearDamping = DROP_DAMPING
  shape := b3.DefaultShapeDef()
  shape.filter.categoryBits = LIQUID
  shape.filter.maskBits = SOLID
  shape.enableHitEvents = true
  shape.baseMaterial.friction = DROP_FRICTION
  shape.baseMaterial.restitution = DROP_BOUNCE
  body := b3.CreateBody(pool.id, desc)
  ball := b3.Sphere{{}, drop.radius}
  _ = b3.CreateSphereShape(body, shape, &ball)
  append(&pool.flying, Flying{body = body, drop = drop})
}

@(private)
spill_fly :: proc(data: rawptr, seconds: f32, spill: ^shared.Spill) {
  pool := &(^World)(data).pool
  clear(&spill.flying)
  clear(&spill.landings)
  if len(pool.flying) == 0 {
    return
  }
  b3.World_Step(pool.id, seconds, SUBSTEPS)
  events := b3.World_GetContactEvents(pool.id)
  for hit in events.hitEvents[:events.hitCount] {
    drop_land(pool, hit.shapeIdA, hit.point, -hit.normal, spill)
    drop_land(pool, hit.shapeIdB, hit.point, hit.normal, spill)
  }
  #reverse for &flying, index in pool.flying {
    flying.age += seconds
    flying.drop.at = b3.Body_GetPosition(flying.body)
    flying.drop.velocity = b3.Body_GetLinearVelocity(flying.body)
    if flying.drop.bounces < 0 || flying.age > LONGEST_FLIGHT || flying.drop.at.y < DEEPEST {
      b3.DestroyBody(flying.body)
      unordered_remove(&pool.flying, index)
    }
  }
  for flying in pool.flying {
    append(&spill.flying, flying.drop)
  }
}

@(private = "file")
drop_land :: proc(pool: ^Pool, shape: b3.ShapeId, at, normal: [3]f32, spill: ^shared.Spill) {
  body := b3.Shape_GetBody(shape)
  for &flying in pool.flying {
    if flying.body == body && flying.drop.bounces >= 0 {
      flying.drop.bounces -= 1
      append(
        &spill.landings,
        shared.Landing {
          at = at,
          normal = linalg.normalize(normal),
          velocity = flying.drop.velocity,
          radius = flying.drop.radius,
        },
      )
      return
    }
  }
}

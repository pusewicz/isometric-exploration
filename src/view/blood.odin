package view

import "core:math"
import "core:math/linalg"

import "../game"
import "../shared"

@(private)
MAX_SPLATS :: 224
@(private = "file")
LONGEST_GAP :: 10 * shared.TICKS_PER_SECOND
@(private = "file")
GRAVITY :: 12.3
@(private = "file")
SALT :: 3301
@(private = "file")
WOUND_HEIGHT :: 1.3
@(private = "file")
LOWEST_WOUND :: 0.3
@(private = "file")
WOUND_SINK_SECONDS :: 0.7
@(private = "file")
BURST_DROPS :: 34
@(private = "file")
DROPS_PER_DAMAGE :: 4
@(private = "file")
DEATH_DROPS :: 44
@(private = "file")
SPURT_SHARE :: 0.25
@(private = "file")
SPURT_TICKS :: [2]f32{5, 45}
@(private = "file")
LAST_SPURT :: int(SPURT_TICKS[1])
@(private = "file")
BACK_SHARE :: 0.2
@(private = "file")
CLOT_SHARE :: 0.12
@(private = "file")
WALL_REACH :: 8
@(private = "file")
TALL_HEIGHT :: 3.0
@(private = "file")
LOW_HEIGHT :: 0.75
@(private = "file")
DRY_SECONDS :: 22
@(private = "file")
LIFE_SECONDS :: 420
@(private = "file")
WASH_SECONDS :: 35
@(private = "file")
GONE :: 0.02
@(private = "file")
SPREAD_SECONDS :: 0.12
@(private = "file")
RUN_SECONDS :: 2.5
@(private = "file")
POOL_SECONDS :: 7
@(private = "file")
POOL_SIZE :: 1.1
@(private = "file")
POOL_AHEAD :: 0.35
@(private = "file")
FLOOR_DEPTH :: 0.3
@(private = "file")
WALL_DEPTH :: 0.75
@(private = "file")
STEEP :: 0.5
@(private = "file")
ROCK_RADIUS :: 0.31
@(private = "file")
STREAK :: 0.16
@(private = "file")
DROP_TINT :: [3]f32{0.58, 0.035, 0.03}
@(private = "file")
CLOT_TINT :: [3]f32{0.42, 0.025, 0.025}
@(private = "file")
CLOT_RADIUS :: 0.065
@(private = "file")
CLOUD_TINT :: [3]f32{0.74, 0.07, 0.065}
@(private = "file")
CLOUD_PUFFS :: 18
@(private = "file")
CLOUD_SECONDS :: 0.6
@(private = "file")
CLOUD_TICKS :: shared.TICKS_PER_SECOND / 15

#assert(BURST_DROPS + DROPS_PER_DAMAGE * game.MOST_CLOSE_DAMAGE + DEATH_DROPS <= shared.MAX_DROPS)

Splat_Kind :: enum u8 {
  Drop,
  Run,
  Pool,
}

Splat :: struct {
  kind:   Splat_Kind,
  tick:   u64,
  at:     [3]f32,
  normal: [3]f32,
  along:  [3]f32,
  size:   [2]f32,
  left:   f32,
  seed:   f32,
}

Burst :: struct {
  tick:   u64,
  number: int,
  at:     [2]f32,
  ahead:  [2]f32,
  drops:  int,
  deadly: bool,
}

Blood :: struct {
  ready:  bool,
  tick:   u64,
  burst:  Burst,
  walls:  game.Board,
  spill:  shared.Spill,
  count:  int,
  splats: [MAX_SPLATS]Splat,
}

@(private)
blood_update :: proc(state: ^State, rules: ^game.State, physics: ^shared.Physics) {
  blood := &state.blood
  if !blood.ready || rules.tick < blood.tick || rules.tick - blood.tick > LONGEST_GAP {
    blood^ = {
      ready = true,
      tick  = rules.tick,
    }
    if physics.world != nil {
      physics.empty(physics.world, GRAVITY)
    }
  }
  fight := &rules.fight
  waits := fight.shots != state.shots && fight.shot.hit && fight.shot.tick <= rules.tick
  for blood.tick < rules.tick {
    blood.tick += 1
    if waits && blood.tick >= fight.shot.tick {
      waits = false
      burst_start(blood, rules, physics)
    }
    burst_step(blood, physics)
    for &splat in blood.splats {
      splat_wear(&splat, rules)
    }
  }
  for id in (fallen(rules) - state.fallen) & game.FIGHTERS {
    pool_add(blood, &rules.actors[id], person_place(rules, id))
  }
}

@(private = "file")
burst_start :: proc(blood: ^Blood, rules: ^game.State, physics: ^shared.Physics) {
  shot := &rules.fight.shot
  impact := impact_of(shot, rules.fight.shots)
  deadly := rules.actors[game.fight_enemy(shot.shooter)].health <= 0
  blood.burst = {
    tick   = blood.tick,
    number = rules.fight.shots,
    at     = impact.at.xz,
    ahead  = impact.ahead,
    drops  = BURST_DROPS + DROPS_PER_DAMAGE * shot.damage + (DEATH_DROPS if deadly else 0),
    deadly = deadly,
  }
  if physics.world == nil {
    return
  }
  for row in shot.target.row - WALL_REACH ..= shot.target.row + WALL_REACH {
    for column in shot.target.column - WALL_REACH ..= shot.target.column + WALL_REACH {
      hex := game.Hex{column, row}
      if !game.hex_is_inside(hex) || blood.walls[row] >> uint(column) & 1 != 0 {
        continue
      }
      height := f32(TALL_HEIGHT) if game.level_is_tall(hex) else LOW_HEIGHT
      if !game.level_is_tall(hex) && !game.level_is_low(hex) {
        continue
      }
      blood.walls[row] |= 1 << uint(column)
      place := game.hex_place(hex)
      half := [2]f32{0.5, math.SQRT_THREE / 4}
      physics.block(
        physics.world,
        {{place.x - half.x, 0, place.y - half.y}, {place.x + half.x, height, place.y + half.y}},
      )
    }
  }
}

@(private = "file")
burst_step :: proc(blood: ^Blood, physics: ^shared.Physics) {
  burst := &blood.burst
  if physics.world == nil || burst.drops == 0 {
    return
  }
  since := int(blood.tick - burst.tick)
  left := burst.drops if since <= LAST_SPURT else 0
  for index in 0 ..< left {
    if drop, tick := burst_drop(burst, index); tick == since {
      physics.spill(physics.world, drop)
    }
  }
  physics.fly(physics.world, shared.TICK_SECONDS, &blood.spill)
  for &landing in blood.spill.landings {
    if !game.level_is_water(game.hex_from_place(landing.at.xz)) {
      splat_land(blood, &landing)
    }
  }
}

@(private = "file")
burst_drop :: proc(burst: ^Burst, index: int) -> (drop: shared.Drop, tick: int) {
  values: [8]f32
  for &value, salt in values {
    value = random(index + burst.number * shared.MAX_DROPS, SALT + salt)
  }
  angle := math.TAU * values[1]
  wide := math.sqrt(values[2])
  across := [2]f32{-burst.ahead.y, burst.ahead.x}
  spurts := values[0] < SPURT_SHARE
  push, rise := 1.2 + 5.2 * values[3] * values[3], 0.4 + 3.6 * values[4]
  cone := f32(1.9)
  if spurts {
    tick = int(math.lerp(SPURT_TICKS[0], SPURT_TICKS[1], values[5]))
    push, rise, cone = 0.3 + 1.2 * values[3], 0.6 + 1.6 * values[4], 0.6
  } else if values[5] < BACK_SHARE {
    push *= -0.45
  }
  if burst.deadly && !spurts {
    push *= 1.15
    rise *= 1.25
  }
  side := across * (math.cos(angle) * wide * cone)
  sunk := f32(tick) * shared.TICK_SECONDS / WOUND_SINK_SECONDS if burst.deadly else 0
  height := math.lerp(f32(WOUND_HEIGHT), LOWEST_WOUND, min(sunk, 1))
  drop.at = {burst.at.x, height + 0.15 * math.sin(angle), burst.at.y}
  drop.velocity = {
    burst.ahead.x * push + side.x,
    rise + math.sin(angle) * wide * 0.8,
    burst.ahead.y * push + side.y,
  }
  drop.radius = 0.018 + 0.034 * values[6] * values[6]
  if !spurts && values[7] < CLOT_SHARE {
    drop.radius = CLOT_RADIUS + 0.03 * values[6]
    drop.bounces = 2
    drop.velocity *= 0.8
  }
  return drop, tick
}

@(private = "file")
splat_add :: proc(blood: ^Blood, splat: Splat) {
  splat := splat
  splat.tick = blood.tick
  splat.left = 1
  splat.seed = random(blood.count, SALT + 20)
  blood.splats[blood.count % MAX_SPLATS] = splat
  blood.count += 1
}

@(private = "file")
splat_land :: proc(blood: ^Blood, landing: ^shared.Landing) {
  normal := landing.normal
  speed := linalg.length(landing.velocity)
  along := landing.velocity - normal * linalg.dot(landing.velocity, normal)
  slide := linalg.length(along)
  size := landing.radius * (2.6 + 0.32 * speed)
  splat := Splat {
    at     = landing.at,
    normal = normal,
    size   = {size * (1 + min(slide * 0.2, 0.9)), size},
  }
  if normal.y < STEEP {
    splat.kind = .Run
    along = [3]f32{0, -1, 0} + normal * normal.y
    splat.size = {size * 3, size * 1.3}
  } else if slide < 0.1 {
    along = {normal.y, -normal.x, 0}
  }
  splat.along = linalg.normalize(along)
  splat_add(blood, splat)
}

@(private = "file")
pool_add :: proc(blood: ^Blood, actor: ^game.Actor, lies: [2]f32) {
  ahead := linalg.normalize(game.direction_step(actor.facing))
  place := lies - ahead * POOL_AHEAD
  splat_add(
    blood,
    {
      kind = .Pool,
      at = {place.x, 0, place.y},
      normal = {0, 1, 0},
      along = {ahead.x, 0, ahead.y},
      size = {POOL_SIZE * 1.25, POOL_SIZE},
    },
  )
}

@(private = "file")
splat_wear :: proc(splat: ^Splat, rules: ^game.State) {
  if splat.left <= 0 {
    return
  }
  worn := f32(1.0 / LIFE_SECONDS)
  if !game.level_is_indoor(game.hex_from_place(splat.at.xz)) {
    worn += rules.sky.rain / WASH_SECONDS
  }
  splat.left -= worn * shared.TICK_SECONDS
  if splat.left < GONE {
    splat.left = 0
  }
}

@(private)
blood_is_near :: proc(stage: ^shared.Stage, blood: ^Blood, rules: ^game.State) -> bool {
  if len(blood.spill.flying) > 0 {
    return true
  }
  reach := game.VIEW_REACH + keep_reach(stage) + POOL_SIZE
  for &splat in blood.splats {
    offset := linalg.abs(splat.at.xz - rules.camera.value)
    if splat.left > 0 && (rules.turning || (offset.x < reach.x && offset.y < reach.y)) {
      return true
    }
  }
  return false
}

@(private)
blood_draw :: proc(c: ^Context, blood: ^Blood, rules: ^game.State) {
  power := knob(c, "Blood", "Amount", 1, 0, 2)
  fresh := knob(c, "Blood", "Wet", 1, 0, 2)
  if power <= 0 {
    return
  }
  card := mesh_index(c, "flame")
  for &splat in blood.splats {
    if splat.left > 0 && splat.tick <= rules.tick {
      splat_draw(c, card, &splat, rules.tick, power, fresh)
    }
  }
  rock := mesh_index(c, "rock_0")
  for &drop in blood.spill.flying {
    drop_draw(c, rock, &drop, power)
  }
  cloud_draw(c, &blood.burst, rules, power)
}

@(private = "file")
splat_draw :: proc(c: ^Context, mesh: int, splat: ^Splat, tick: u64, power, wet: f32) {
  age := f32(tick - splat.tick) * shared.TICK_SECONDS
  seconds := f32(POOL_SECONDS if splat.kind == .Pool else SPREAD_SECONDS)
  grown := math.lerp(f32(0.35), 1, 1 - math.exp(-3 * age / seconds)) * math.sqrt(power)
  ran := 1 - math.exp(-3 * age / RUN_SECONDS)
  across := linalg.cross(splat.normal, splat.along)
  depth := f32(FLOOR_DEPTH)
  if splat.kind == .Run || splat.at.y > FLOOR_DEPTH {
    depth = WALL_DEPTH
  }
  axes := [3][3]f32 {
    splat.along * splat.size.x * grown,
    splat.normal * depth,
    across * splat.size.y * grown,
  }
  rows: [3][4]f32
  for row in 0 ..< 3 {
    rows[row] = {axes[0][row], axes[1][row], axes[2][row], splat.at[row]}
  }
  push(
    c,
    {
      rows = rows,
      tint = {
        math.smoothstep(f32(0), 0.5, splat.left),
        wet * math.exp(-age / DRY_SECONDS),
        ran,
        1,
      },
      phase = splat.seed,
      custom = f32(splat.kind),
      mesh = u32(mesh),
      flags = {.Spilled},
    },
  )
}

@(private = "file")
drop_draw :: proc(c: ^Context, mesh: int, drop: ^shared.Drop, power: f32) {
  speed := linalg.length(drop.velocity)
  at := drop.at + drop.velocity * (c.part * shared.TICK_SECONDS)
  along := drop.velocity / speed if speed > 0.01 else [3]f32{0, 1, 0}
  across := linalg.normalize(linalg.cross(along, [3]f32{0.31, 0.17, 0.93}))
  other := linalg.cross(along, across)
  is_clot := drop.radius >= CLOT_RADIUS
  size := drop.radius / ROCK_RADIUS * math.sqrt(power)
  long := size * (1 + speed * STREAK * (0.4 if is_clot else 1))
  tint := CLOT_TINT if is_clot else DROP_TINT
  rows: [3][4]f32
  for row in 0 ..< 3 {
    rows[row] = {across[row] * size, along[row] * long, other[row] * size, at[row]}
  }
  push(
    c,
    {
      rows = rows,
      tint = {tint.x, tint.y, tint.z, 1},
      id = DEBRIS_ID,
      custom = shared.LIQUID_CUSTOM,
      mesh = u32(mesh),
      flags = {.No_Shadow},
    },
  )
}

@(private = "file")
cloud_draw :: proc(c: ^Context, burst: ^Burst, rules: ^game.State, power: f32) {
  if burst.drops == 0 {
    return
  }
  shown := (rules.tick - burst.tick) / CLOUD_TICKS * CLOUD_TICKS
  time := f32(shown) * shared.TICK_SECONDS
  if time >= CLOUD_SECONDS {
    return
  }
  drift := puff_drift(rules, burst.tick, burst.at)
  for index in 0 ..< CLOUD_PUFFS {
    values: [6]f32
    for &value, salt in values {
      value = random(index + burst.number * CLOUD_PUFFS, SALT + 30 + salt)
    }
    age := time / (CLOUD_SECONDS * (0.5 + 0.5 * values[0]))
    if age >= PUFF_OLDEST {
      continue
    }
    angle := math.TAU * values[1]
    spread := 1 - math.exp(-9 * time)
    way := burst.ahead * (1.5 * values[2] - 0.25)
    way += [2]f32{math.cos(angle), math.sin(angle)} * 0.45 * values[3]
    place := burst.at + way * spread + drift * time
    size := (0.1 + 0.12 * values[4] + 0.34 * spread) * math.sqrt(power)
    if burst.deadly {
      size *= 1.25
    }
    height := WOUND_HEIGHT + (values[5] - 0.4) * 0.8 * spread - 0.9 * time * time
    puff_draw(c, {place.x, height, place.y}, size, SMOKE_KIND + age, values[0], CLOUD_TINT)
  }
}

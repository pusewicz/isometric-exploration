package view

import "core:fmt"
import "core:math"

import "../game"
import "../shared"

SEE_THROUGH_RADIUS :: [2]f32{1.45, 1.9}
CHEST_HEIGHT :: 1.15
MAX_LAMPS :: 12
CELL :: [2]f32{2.2, 6.2}
FIRE_SINK :: 0.10
FIRE_USUAL_GLOW :: 0.067

@(private = "file", rodata)
ACTOR_NAMES := [game.Actor_Id]string {
  .Drifter = "drifter",
  .Tinker  = "tinker",
  .Keeper  = "keeper",
  .Raider  = "keeper",
}

@(private = "file", rodata)
CLIP_NAMES := [game.Activity]string {
  .Stand  = "fidget",
  .Fidget = "fidget",
  .Walk   = "walk",
  .Use    = "use",
  .Shoot  = "use",
  .Reload = "use",
  .Hurt   = "fidget",
  .Fall   = "fidget",
  .Down   = "fidget",
  .Away   = "fidget",
}

when ODIN_OS == .JS {
  @(rodata)
  SCENE_ASSETS: [shared.Scene_Id]shared.Scene_Assets
} else {
  @(rodata)
  SCENE_ASSETS := [shared.Scene_Id]shared.Scene_Assets {
    .Camp = {
      models = #load("../../assets/scenes/camp/models.pack"),
      textures = #load("../../assets/scenes/camp/textures.png"),
    },
  }
}

@(private)
scene_draw :: proc(c: ^Context, rules: ^game.State, fire: ^Fire, lamps: f32) {
  draw_nodes(c, "ground", {.No_Shadow}, id = GROUND_ID)
  draw_nodes(c, "prop")
  draw_nodes(c, "tall", {.Cut})
  draw_nodes(c, "wall", {.Cut}, id = WALL_ID)
  if !game.roof_is_open(rules) || c.stage.perspective > 0.5 {
    draw_nodes(c, "roof", {.Cut}, id = ROOF_ID)
  }
  for &actor, id in rules.actors {
    if actor.activity == .Away {
      continue
    }
    place := game.actor_place(&actor)
    draw_actor(c, id, actor.activity, actor.facing, game.pose_index(&actor), place)
  }
  player := game.actor_place(&rules.actors[game.PLAYER])
  c.stage.cut = {
    on     = !c.stage.turned,
    at     = {player.x, CHEST_HEIGHT, player.y},
    radius = SEE_THROUGH_RADIUS,
  }
  draw_fire(c, fire, lamps)
  draw_lamps(c, rules, lamps)
  if goal, walking := rules.actors[game.PLAYER].goal.?; walking {
    cursor_place(c, "cursor_walk", goal)
  }
}

@(private = "file")
draw_actor :: proc(
  c: ^Context,
  id: game.Actor_Id,
  activity: game.Activity,
  facing: game.Direction,
  pose: int,
  place: [2]f32,
) {
  buffer: [shared.PACK_NAME]u8
  name := fmt.bprintf(buffer[:], "%s_%s", ACTOR_NAMES[id], CLIP_NAMES[activity])
  step := game.direction_step(facing)
  draw(
    c,
    name,
    {
      at = {place.x, 0, place.y},
      turn = {0, math.atan2(step.x, step.y), 0},
      frame = pose,
      id = FIRST_ACTOR_ID + int(id),
    },
  )
}

@(private = "file")
draw_fire :: proc(c: ^Context, fire: ^Fire, lamps: f32) {
  place := node_place(c, "mark_fire")
  mesh := mesh_index(c, "flame")
  card := &c.pack.meshes[mesh]
  wide := f32(card.high.x) - f32(card.low.x)
  high := f32(card.high.y) - f32(card.low.y)
  fire_fill(fire, &c.stage.fire)
  draw(
    c,
    mesh,
    {
      at = place - {0, FIRE_SINK, 0},
      scale = {
        shared.FIRE_COLUMNS * shared.FIRE_CELL / wide,
        shared.FIRE_ROWS * shared.FIRE_CELL / high,
        1,
      },
      id = FLAME_ID,
      flags = {.Billboard, .No_Shadow},
    },
  )
  power := clamp(fire.glow / FIRE_USUAL_GLOW, 0.6, 1.7) * 1.2 * lamps
  light(c, place + {0, 0.9, 0.25}, 9, [3]f32{2.3, 0.95, 0.30} * power, shadow = true)
}

@(private = "file")
draw_lamps :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  shop := node_place(c, "mark_shop_lamp")
  if rules.lamp_on {
    light(c, shop, 7.5, [3]f32{2.5, 1.65, 0.85} * max(lamps, 0.8), shadow = true)
  }
  draw_nodes(c, "shoplamp", {.No_Shadow}, glow = 0.9 if rules.lamp_on else 0)
  draw_nodes(c, "lantern", {.No_Shadow}, glow = 0 if rules.mood == .Day else 0.85)
  if rules.mood == .Day {
    return
  }
  for index in 0 ..< MAX_LAMPS {
    buffer: [shared.PACK_NAME]u8
    node, found := shared.pack_node(&c.pack, fmt.bprintf(buffer[:], "mark_lamp_%d", index))
    if !found {
      break
    }
    rows := shared.pack_rows(&c.pack.nodes[node])
    place := [3]f32{rows[0].w, rows[1].w, rows[2].w}
    shadow := index < 3 && rules.mood != .Morning
    light(c, place, 6.5, [3]f32{1.1, 1.7, 1.4} * lamps, shadow = shadow)
  }
}

@(private)
cursor_draw :: proc(c: ^Context, rules: ^game.State, hover: game.Hex) {
  if !game.hex_is_inside(hover) {
    return
  }
  _, spot, possible := game.order_target(rules, hover)
  center := hover
  name := "cursor_walk"
  if !possible {
    name = "cursor_no"
  } else if kind, ok := spot.?; ok {
    name = "cursor_use"
    center = game.LEVEL_SPOTS[kind].hex
  }
  cursor_place(c, name, center)
}

@(private = "file")
cursor_place :: proc(c: ^Context, name: string, hex: game.Hex) {
  place := game.hex_place(hex)
  draw(c, name, {at = {place.x, 0.03, place.y}, id = CURSOR_ID, flags = {.No_Shadow}})
}

@(private)
exhibit_draw :: proc(c: ^Context, exhibit: game.Exhibit) {
  index := int(exhibit) - 1
  actor := game.Actor_Id(index % game.EXHIBIT_PEOPLE)
  activity := game.Activity.Walk
  columns, stride := 8, game.WALK_UNITS / 8
  if index >= 2 * game.EXHIBIT_PEOPLE {
    activity = .Fidget
    columns, stride = 12, 2
  } else if index >= game.EXHIBIT_PEOPLE {
    activity = .Use
    columns, stride = 14, 1
  }
  draw(c, "sheet_floor", {id = GROUND_ID, flags = {.No_Shadow}})
  for direction in game.Direction {
    for column in 0 ..< columns {
      place := [2]f32 {
        (f32(column) - f32(columns - 1) / 2) * CELL.x - 0.4,
        (f32(direction) - 2.5) * CELL.y + 2.4,
      }
      draw_actor(c, actor, activity, direction, column * stride, place)
    }
  }
}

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

@(private = "file", rodata)
ACTOR_NAMES := [game.Actor_Id]string {
  .Drifter = "drifter",
  .Tinker  = "tinker",
  .Keeper  = "keeper",
  .Raider  = "raider",
}

@(private = "file", rodata)
CLIP_NAMES := [game.Activity]string {
  .Stand  = "fidget",
  .Fidget = "fidget",
  .Walk   = "walk",
  .Use    = "use",
  .Shoot  = "shoot",
  .Reload = "reload",
  .Hurt   = "hurt",
  .Fall   = "fall",
  .Down   = "fall",
  .Away   = "ready",
}

@(private = "file")
Exhibit_Sheet :: struct {
  mesh:    string,
  columns: int,
  stride:  int,
}

@(private = "file", rodata)
EXHIBIT_SHEETS := [game.Exhibit]Exhibit_Sheet {
  .None           = {},
  .Drifter_Walk   = {"drifter_walk", 8, 3},
  .Tinker_Walk    = {"tinker_walk", 8, 3},
  .Keeper_Walk    = {"keeper_walk", 8, 3},
  .Drifter_Use    = {"drifter_use", 14, 1},
  .Tinker_Use     = {"tinker_use", 14, 1},
  .Keeper_Use     = {"keeper_use", 14, 1},
  .Drifter_Fidget = {"drifter_fidget", 12, 2},
  .Tinker_Fidget  = {"tinker_fidget", 12, 2},
  .Keeper_Fidget  = {"keeper_fidget", 12, 2},
  .Drifter_Stalk  = {"drifter_stalk", 8, 3},
  .Drifter_Shoot  = {"drifter_shoot", 12, 1},
  .Drifter_Reload = {"drifter_reload", 16, 1},
  .Drifter_Hurt   = {"drifter_hurt", 6, 1},
  .Drifter_Fall   = {"drifter_fall", 12, 1},
  .Raider_Fidget  = {"raider_fidget", 12, 2},
  .Raider_Stalk   = {"raider_stalk", 8, 3},
  .Raider_Shoot   = {"raider_shoot", 12, 1},
  .Raider_Reload  = {"raider_reload", 16, 1},
  .Raider_Hurt    = {"raider_hurt", 6, 1},
  .Raider_Fall    = {"raider_fall", 12, 1},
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
scene_draw :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  draw_nodes(c, "ground", {.No_Shadow}, id = GROUND_ID)
  draw_water(c)
  draw_nodes(c, "prop")
  draw_nodes(c, "tall", {.Cut})
  draw_nodes(c, "wall", {.Cut}, id = WALL_ID)
  roof := shared.Instance_Flags{.Cut}
  if game.roof_is_open(rules) && c.stage.perspective <= 0.5 {
    roof = {.Only_Rain}
    c.stage.room = shop_room(c)
  }
  draw_nodes(c, "roof", roof, id = ROOF_ID)
  for &actor, id in rules.actors {
    if actor.activity == .Away {
      continue
    }
    place := game.actor_place(&actor)
    buffer: [shared.PACK_NAME]u8
    armed := id == .Raider || (id == game.PLAYER && rules.fight.phase != .Quiet)
    mesh := actor_mesh(buffer[:], id, actor.activity, armed)
    draw_actor(c, id, mesh, actor.facing, game.pose_index(&actor), place)
  }
  player := game.actor_place(&rules.actors[game.PLAYER])
  c.stage.cut = {
    on     = !c.stage.turned,
    at     = {player.x, CHEST_HEIGHT, player.y},
    radius = SEE_THROUGH_RADIUS,
  }
  draw_fire(c, rules, lamps)
  shot_draw(c, rules)
  impact_draw(c, rules)
  draw_lamps(c, rules, lamps)
  if goal, walking := rules.actors[game.PLAYER].goal.?; walking {
    cursor_place(c, "cursor_walk", goal)
  }
}

@(private = "file")
shop_room :: proc(c: ^Context) -> shared.Room {
  side := &c.pack.meshes[mesh_index(c, "wall_right")]
  rows := node_rows(c, "wall_right")
  return {
    open = true,
    center = {rows[0].w, rows[2].w},
    along = {rows[0].x, rows[2].x},
    half = {(f32(side.low.x) + f32(side.high.x)) / 2, f32(side.high.z)},
    height = f32(side.high.y),
  }
}

@(private)
actor_mesh :: proc(
  buffer: []u8,
  id: game.Actor_Id,
  activity: game.Activity,
  armed: bool,
) -> string {
  return fmt.bprintf(buffer, "%s_%s", ACTOR_NAMES[id], clip_name(activity, armed))
}

@(private = "file")
clip_name :: proc(activity: game.Activity, armed: bool) -> string {
  if armed && activity == .Stand {
    return "ready"
  }
  if armed && activity == .Walk {
    return "stalk"
  }
  return CLIP_NAMES[activity]
}

@(private = "file")
draw_actor :: proc(
  c: ^Context,
  id: game.Actor_Id,
  mesh: string,
  facing: game.Direction,
  pose: int,
  place: [2]f32,
) {
  step := game.direction_step(facing)
  draw(
    c,
    mesh,
    {
      at = {place.x, 0, place.y},
      turn = {0, math.atan2(step.x, step.y), 0},
      frame = pose,
      id = FIRST_ACTOR_ID + int(id),
    },
  )
}

@(private = "file")
draw_water :: proc(c: ^Context) {
  name := "water_pond"
  draw_nodes(c, name, {.No_Shadow}, id = WATER_ID)
  place := node_place(c, name)
  mesh := &c.pack.meshes[mesh_index(c, name)]
  water := &c.stage.water
  water.on = true
  for axis in 0 ..< 3 {
    water.low[axis] = place[axis] + f32(mesh.low[axis])
    water.high[axis] = place[axis] + f32(mesh.high[axis])
  }
  water.sky = clouds_haze(c, HAZE[c.mood])
}

@(private = "file")
draw_fire :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  fire := fire_at(rules)
  place := node_place(c, "mark_fire")
  mesh := mesh_index(c, "flame")
  card := &c.pack.meshes[mesh]
  wide := f32(card.high.x) - f32(card.low.x)
  high := f32(card.high.y) - f32(card.low.y)
  draw(
    c,
    mesh,
    {
      at = place - {0, FIRE_SINK, 0},
      scale = {fire.size.x / wide, fire.size.y / high, 1},
      lean = fire.lean * fire.size.y / high,
      phase = f32(fire.frame),
      id = FLAME_ID,
      flags = {.Billboard, .No_Shadow},
    },
  )
  power := clamp(fire.glow, 0.6, 1.7) * 1.2 * lamps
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
  if rules.fight.phase != .Quiet {
    offer := game.fight_offer(rules, hover)
    if offer.refusal == .None {
      cursor_place(c, "cursor_use" if offer.kind == .Shoot else "cursor_walk", hover)
    } else if offer.refusal != .Busy && offer.refusal != .Here {
      cursor_place(c, "cursor_no", hover)
    }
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
  sheet := EXHIBIT_SHEETS[exhibit]
  draw(c, "sheet_floor", {id = GROUND_ID, flags = {.No_Shadow}})
  for direction in game.Direction {
    for column in 0 ..< sheet.columns {
      place := [2]f32 {
        (f32(column) - f32(sheet.columns - 1) / 2) * CELL.x - 0.4,
        (f32(direction) - 2.5) * CELL.y + 2.4,
      }
      draw_actor(c, game.PLAYER, sheet.mesh, direction, column * sheet.stride, place)
    }
  }
}

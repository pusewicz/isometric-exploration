package view

import "core:fmt"
import "core:math"
import "core:strings"

import "../../build/materials"
import "../game"
import "../shared"

SEE_THROUGH_RADIUS :: [2]f32{1.45, 1.9}
CHEST_HEIGHT :: 1.15
MAX_LAMPS :: 12
CELL :: [2]f32{2.2, 5.6}
FIRE_SINK :: 0.10
CAT_STRIDES :: 4
CAT_POSE_UNITS :: 5
WHISPER_SECONDS :: 11
SHOP_LAMP_ROOM :: 1.4

@(private = "file", rodata)
ACTOR_NAMES := #partial [game.Actor_Id]string {
  .Tinker  = "tinker",
  .Keeper  = "keeper",
  .Raider  = "raider",
  .Cat     = "cat",
  .Peddler = "peddler",
  .Beggar  = "beggar",
  .Sounder = "sounder",
  .Doorman = "doorman",
}

@(private = "file", rodata)
CHARACTER_NAMES := [game.Character]string {
  .Drifter     = "drifter",
  .Diver       = "diver",
  .Lamplighter = "lamplighter",
  .Courier     = "courier",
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
  .Sleep  = "sleep",
  .Play   = "play",
  .Love   = "love",
  .Run    = "run",
  .Work   = "work",
  .Talk   = "talk",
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
      models = #load("../../assets/scenes/camp/models/index.pack"),
      parts = {
        .Camp = #load("../../assets/scenes/camp/models/camp.pack"),
        .Tinker = #load("../../assets/scenes/camp/models/tinker.pack"),
        .Keeper = #load("../../assets/scenes/camp/models/keeper.pack"),
        .Fight = #load("../../assets/scenes/camp/models/fight.pack"),
        .Cat = #load("../../assets/scenes/camp/models/cat.pack"),
        .North = #load("../../assets/scenes/camp/models/north.pack"),
        .East = #load("../../assets/scenes/camp/models/east.pack"),
        .South = #load("../../assets/scenes/camp/models/south.pack"),
        .Cemetery = #load("../../assets/scenes/camp/models/cemetery.pack"),
        .Ghost = #load("../../assets/scenes/camp/models/ghost.pack"),
        .Drifter = #load("../../assets/scenes/camp/models/drifter.pack"),
        .Diver = #load("../../assets/scenes/camp/models/diver.pack"),
        .Lamplighter = #load("../../assets/scenes/camp/models/lamplighter.pack"),
        .Courier = #load("../../assets/scenes/camp/models/courier.pack"),
        .Peddler = #load("../../assets/scenes/camp/models/peddler.pack"),
        .Beggar = #load("../../assets/scenes/camp/models/beggar.pack"),
        .Sounder = #load("../../assets/scenes/camp/models/sounder.pack"),
        .Doorman = #load("../../assets/scenes/camp/models/doorman.pack"),
        .Wardrobe = #load("../../assets/scenes/camp/models/wardrobe.pack"),
      },
      loaded = ~shared.Model_Parts{},
      textures = #load("../../assets/scenes/camp/textures.png"),
    },
  }
}

scene_assets :: proc() -> [shared.Scene_Id]shared.Scene_Assets {
  assets := SCENE_ASSETS
  assets[.Camp].materials = materials.MATERIALS[:]
  return assets
}

@(private)
scene_draw :: proc(c: ^Context, rules: ^game.State, lamps: f32, sway: ^Sway_Poses) {
  draw_nodes(c, "ground", {.No_Shadow}, id = GROUND_ID)
  draw_water(c)
  fireflies_draw(c, rules)
  draw_nodes(c, "prop")
  draw_nodes(c, "tall", {.Cut}, solid_below = FIGURE_HEIGHT)
  draw_nodes(c, "wall", {.Cut}, id = WALL_ID)
  yard_draw(c, rules)
  yonder_draw(c, rules, lamps)
  roof := shared.Instance_Flags{.Cut}
  if game.roof_is_open(rules) && c.stage.perspective <= 0.5 {
    roof = {.Only_Rain}
    c.stage.room = shop_room(c)
  }
  draw_nodes(c, "roof", roof, id = ROOF_ID)
  meshes: [game.Character][game.Activity]int
  outfit := outfit_worn(c, rules)
  for index in 0 ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    actor := game.actor_at(rules, id)
    if actor.activity == .Away {
      continue
    }
    if id == .Cart {
      cart_draw(c, rules, lamps)
      continue
    }
    place := game.actor_place(actor)
    armed := id == .Raider || (id == game.PLAYER && rules.fight.phase != .Quiet)
    mesh: int
    if game.is_guest(id) {
      known := &meshes[actor.character][actor.activity]
      if known^ == 0 {
        known^ = 1 + actor_mesh_index(c, id, actor, armed)
      }
      mesh = known^ - 1
    } else {
      mesh = actor_mesh_index(c, id, actor, armed)
    }
    facing := actor.facing
    if id == .Doorman && door_is_open(rules) {
      mesh = mesh_index(c, "doorman_open")
      facing = door_facing(facing)
      door_light(c, place, facing)
    }
    pose := game.pose_index(actor)
    if id == .Cat {
      pose = cat_pose(actor, mesh_frames(c, mesh))
    }
    if id == game.PLAYER && outfit != .None {
      clip := clip_name(actor.activity, armed)
      figure_draw(c, id, outfit, clip, facing, pose, place)
      figure_draw(c, id, outfit, clip, facing, pose, place, {.Outlined})
      continue
    }
    draw_actor(c, id, mesh, facing, pose, place)
    if id == game.PLAYER {
      draw_actor(c, id, mesh, facing, pose, place, {.Outlined})
    }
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
  draw_lamps(c, rules, lamps, sway)
  draw_whispers(c, rules, lamps)
  ghost_draw(c, rules, lamps)
  radio_turn := [3]f32{0, node_yaw(c, "mark_radio"), 0}
  draw(c, "radio", {at = node_place(c, "mark_radio"), turn = radio_turn, id = RADIO_ID})
}

@(private = "file")
cat_pose :: proc(actor: ^game.Actor, frames: int) -> int {
  if actor.activity == .Walk {
    return int(actor.stride) * CAT_STRIDES * frames / game.WALK_UNITS
  }
  return int(actor.units) / CAT_POSE_UNITS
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

@(private = "file")
actor_mesh_index :: proc(c: ^Context, id: game.Actor_Id, actor: ^game.Actor, armed: bool) -> int {
  buffer: [shared.PACK_NAME]u8
  return mesh_index(c, actor_mesh(buffer[:], id, actor.character, actor.activity, armed))
}

@(private)
actor_mesh :: proc(
  buffer: []u8,
  id: game.Actor_Id,
  character: game.Character,
  activity: game.Activity,
  armed: bool,
) -> string {
  if id == .Cat && activity == .Stand {
    return "cat_sit"
  }
  is_player := id == game.PLAYER || game.is_guest(id)
  name := CHARACTER_NAMES[character] if is_player else ACTOR_NAMES[id]
  return fmt.bprintf(buffer, "%s_%s", name, clip_name(activity, armed))
}

@(private = "file")
clip_name :: proc(activity: game.Activity, armed: bool) -> string {
  if armed && activity == .Stand {
    return "ready"
  }
  if armed && activity == .Walk {
    return "stalk"
  }
  if armed && activity == .Run {
    return "charge"
  }
  return CLIP_NAMES[activity]
}

@(private)
actor_outline :: proc(id: game.Actor_Id) -> int {
  if game.is_guest(id) {
    return FIRST_GUEST_ID + (int(id) - int(game.FIRST_GUEST)) % GUEST_IDS
  }
  if id >= .Peddler {
    return FIRST_GUEST_ID + (int(id) - int(game.Actor_Id.Peddler)) % GUEST_IDS
  }
  return FIRST_ACTOR_ID + int(id)
}

@(private = "file")
draw_actor :: proc(
  c: ^Context,
  id: game.Actor_Id,
  mesh: int,
  facing: game.Direction,
  pose: int,
  place: [2]f32,
  flags := shared.Instance_Flags{},
) {
  step := game.direction_step(facing)
  draw(
    c,
    mesh,
    {
      at = {place.x, 0, place.y},
      turn = {0, math.atan2(step.x, step.y), 0},
      frame = pose,
      id = actor_outline(id),
      flags = flags,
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
  water.sky = clouds_haze(c, c.day.haze)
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
draw_lamps :: proc(c: ^Context, rules: ^game.State, lamps: f32, sway: ^Sway_Poses) {
  shop := node_place(c, "mark_shop_lamp")
  if rules.lamp_on {
    power := max(lamps, 0.8)
    light(c, shop, 7.5, [3]f32{2.5, 1.65, 0.85} * power, shadow = true, room = SHOP_LAMP_ROOM)
  }
  draw_nodes(c, "shoplamp", {.No_Shadow}, glow = 0.9 if rules.lamp_on else 0)
  hangers := 0
  for &node, index in c.pack.nodes {
    if node.mesh >= 0 && strings.has_prefix(shared.pack_text(&node.name), "lantern") {
      rows := hang(shared.pack_rows(&node), sway.hangers[hangers])
      draw_node(c, index, rows, {.No_Shadow}, glow = 0.85 * c.day.lit)
      hangers += 1
    }
  }
  if c.day.lit <= 0 {
    return
  }
  for index in 0 ..< MAX_LAMPS {
    buffer: [shared.PACK_NAME]u8
    node, found := shared.pack_node(&c.pack, fmt.bprintf(buffer[:], "mark_lamp_%d", index))
    if !found {
      break
    }
    rows := shared.pack_rows(&c.pack.nodes[node])
    place := hang_point(
      {rows[0].w, rows[1].w, rows[2].w},
      node_place(c, fmt.bprintf(buffer[:], "lantern_%d", index)),
      sway.hangers[index],
    )
    shadow := index < 3 && c.day.lamp_shadows
    light(c, place, 6.5, [3]f32{1.1, 1.7, 1.4} * lamps * c.day.lit, shadow = shadow)
  }
}

@(private = "file")
draw_whispers :: proc(c: ^Context, rules: ^game.State, lamps: f32) {
  breath := f32(rules.tick % (WHISPER_SECONDS * shared.TICKS_PER_SECOND))
  breath /= WHISPER_SECONDS * shared.TICKS_PER_SECOND
  power := c.day.lit * (0.7 + 0.3 * math.sin(breath * math.TAU))
  draw_nodes(c, "whisper", {.No_Shadow, .Cut}, glow = 0.9 * power)
  if c.day.lit <= 0 {
    return
  }
  light(c, node_place(c, "mark_hand"), 8, [3]f32{0.7, 1.5, 1.25} * lamps * power)
}

@(private)
exhibit_draw :: proc(
  c: ^Context,
  exhibit: game.Exhibit,
  character: game.Character,
  outfit: game.Outfit,
) {
  sheet := EXHIBIT_SHEETS[exhibit]
  buffer: [shared.PACK_NAME]u8
  drifter := CHARACTER_NAMES[.Drifter]
  dressed := outfit != .None && strings.has_prefix(sheet.mesh, drifter)
  clip := sheet.mesh[len(drifter) + 1:] if dressed else ""
  if character != .Drifter && strings.has_prefix(sheet.mesh, drifter) {
    end := sheet.mesh[len(drifter):]
    sheet.mesh = fmt.bprintf(buffer[:], "%s%s", CHARACTER_NAMES[character], end)
  }
  draw(c, "sheet_floor", {id = GROUND_ID, flags = {.No_Shadow}})
  for direction in game.Direction {
    for column in 0 ..< sheet.columns {
      place := [2]f32 {
        (f32(column) - f32(sheet.columns - 1) / 2) * CELL.x - 0.4,
        (f32(direction) - 2.5) * CELL.y + 2.4,
      }
      pose := column * sheet.stride
      if dressed {
        figure_draw(c, game.PLAYER, outfit, clip, direction, pose, place)
        continue
      }
      draw_actor(c, game.PLAYER, mesh_index(c, sheet.mesh), direction, pose, place)
    }
  }
}

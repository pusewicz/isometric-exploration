package view

import "core:math/linalg"

import "../game"
import "../shared"

@(private = "file")
NEEDED_MARGIN :: -6
@(private = "file")
WANTED_MARGIN :: 8

@(private = "file", rodata)
CHARACTER_PARTS := [game.Character]shared.Model_Part {
  .Drifter     = .Drifter,
  .Diver       = .Diver,
  .Lamplighter = .Lamplighter,
  .Courier     = .Courier,
}

@(private = "file", rodata)
ACTOR_PARTS := #partial [game.Actor_Id]shared.Model_Part {
  .Tinker = .Tinker,
  .Keeper = .Keeper,
  .Raider = .Fight,
  .Cat    = .Cat,
}

@(private)
parts_select :: proc(stage: ^shared.Stage, rules: ^game.State, scene: ^shared.Scene_Assets) {
  missing := ~scene.loaded
  if missing == {} {
    return
  }
  if rules.exhibit != .None {
    stage.needed = ~{}
    return
  }
  player := &rules.actors[game.PLAYER]
  stage.needed = {.Camp, CHARACTER_PARTS[player.character]}
  if rules.fight.phase != .Quiet || rules.actors[.Raider].activity != .Away {
    stage.needed += {.Fight}
  }
  for index in 0 ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    actor := game.actor_at(rules, id)
    if actor.activity != .Away {
      stage.wanted += {
        CHARACTER_PARTS[actor.character] if game.is_guest(id) else actor_part(id, actor),
      }
    }
  }
  if pack, opened := shared.pack_open(scene.models); opened {
    stage.needed += parts_near(&pack, missing, rules.camera.value, NEEDED_MARGIN)
    stage.wanted += parts_near(&pack, missing, rules.camera.value, WANTED_MARGIN)
  }
}

@(private = "file")
actor_part :: proc(id: game.Actor_Id, actor: ^game.Actor) -> shared.Model_Part {
  return CHARACTER_PARTS[actor.character] if id == game.PLAYER else ACTOR_PARTS[id]
}

@(private)
parts_near :: proc(
  pack: ^shared.Pack,
  missing: shared.Model_Parts,
  middle: [2]f32,
  margin: f32,
) -> (
  near: shared.Model_Parts,
) {
  reach := game.VIEW_REACH + margin
  for &node in pack.nodes {
    if node.mesh < 0 {
      continue
    }
    mesh := &pack.meshes[node.mesh]
    part := shared.Model_Part(mesh.part)
    if part not_in missing || part in near {
      continue
    }
    low, high := box_ends(shared.pack_rows(&node), mesh)
    away := linalg.max(low - middle, middle - high)
    if away.x < reach.x && away.y < reach.y {
      near += {part}
    }
  }
  return near
}

@(private = "file")
box_ends :: proc(rows: [3][4]f32, mesh: ^shared.Pack_Mesh) -> (low, high: [2]f32) {
  for row, end in ([2]int{0, 2}) {
    low[end], high[end] = rows[row].w, rows[row].w
    for axis in 0 ..< 3 {
      a, b := rows[row][axis] * f32(mesh.low[axis]), rows[row][axis] * f32(mesh.high[axis])
      low[end] += min(a, b)
      high[end] += max(a, b)
    }
  }
  return low, high
}

package view

import "core:math"

import "../game"
import "../shared"

Pieces :: bit_set[Piece;u64]

@(private, rodata)
OUTFITS := [game.Outfit]Pieces {
  .None      = {},
  .Scavenger = {
    .Head_Pale,
    .Gloves,
    .Shirt,
    .Trousers,
    .Boots,
    .Long_Coat,
    .Cap,
    .Goggles_Up,
    .Coral_Scarf,
    .Backpack,
    .Belt,
  },
  .Guard     = {
    .Head_Dark,
    .Arms_Dark,
    .Hands_Dark,
    .Vest,
    .Work_Trousers,
    .Tall_Boots,
    .Plates,
    .Helmet,
    .Wrap_Scarf,
    .Belt,
    .Pipe_Rifle,
  },
  .Traveller = {
    .Head_Pale,
    .Arms_Pale,
    .Hands_Pale,
    .Shirt,
    .Trousers,
    .Tall_Boots,
    .Straw_Hat,
    .Coral_Scarf,
    .Backpack,
    .Belt,
  },
  .Lookout   = {
    .Head_Dark,
    .Arms_Dark,
    .Gloves,
    .Vest,
    .Trousers,
    .Boots,
    .Oilskin_Coat,
    .Straw_Hat,
    .Goggles,
    .Wrap_Scarf,
    .Pipe_Rifle,
  },
  .Worker    = {.Head_Dark, .Arms_Dark, .Hands_Dark, .Vest, .Work_Trousers, .Boots, .Cap, .Belt},
}

@(private)
outfit_worn :: proc(c: ^Context, rules: ^game.State) -> game.Outfit {
  value := knob(c, "Wardrobe", "Outfit", f32(rules.outfit), 0, len(game.Outfit) - 1)
  outfit := game.Outfit(value + 0.5)
  if outfit != .None && .Wardrobe not_in c.loaded {
    c.stage.wanted += {.Wardrobe}
    return .None
  }
  return outfit
}

@(private)
pieces_seen :: proc(worn: Pieces) -> (seen: Pieces) {
  hidden: bit_set[Slot]
  for piece in worn {
    hidden += PIECE_HIDES[piece]
  }
  for piece in worn {
    if PIECE_SLOTS[piece] not_in hidden {
      seen += {piece}
    }
  }
  return seen
}

@(private)
pose_row :: proc(clip: string, pose: int) -> (row: int, ok: bool) {
  for found in POSE_CLIPS {
    if found.name == clip {
      return found.first + (pose % found.frames + found.frames) % found.frames, true
    }
  }
  return 0, false
}

@(private)
figure_draw :: proc(
  c: ^Context,
  id: game.Actor_Id,
  outfit: game.Outfit,
  clip: string,
  facing: game.Direction,
  pose: int,
  place: [2]f32,
  flags := shared.Instance_Flags{},
) {
  row, _ := pose_row(clip, pose)
  step := game.direction_step(facing)
  for piece in pieces_seen(OUTFITS[outfit]) {
    draw(
      c,
      PIECE_MESHES[piece],
      {
        at = {place.x, 0, place.y},
        turn = {0, math.atan2(step.x, step.y), 0},
        phase = f32(row),
        id = actor_outline(id),
        flags = flags + {.Posed},
      },
    )
  }
}

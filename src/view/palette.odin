package view

import "../shared"

SLOW_FIRE :: 0
FAST_FIRE :: SLOW_FIRE + shared.FIRE_COLORS
FLAME_COLORS :: FAST_FIRE + shared.FIRE_COLORS
FIXED_COLORS :: FLAME_COLORS + shared.FLAME_SHADES
SLOW_STEPS_PER_SECOND :: 5
FAST_STEPS_PER_SECOND :: 7
SMALL_PALETTE :: 64

@(private = "file", rodata)
FIXED := [FIXED_COLORS]u32 {
  0xe85a16,
  0xbe3a0e,
  0x7a1e0c,
  0xf98a28,
  0xd24a10,
  0x3a120c,
  0x66200e,
  0x9c3410,
  0x66200e,
  0x3a120c,
  0x6a1c0c,
  0x942a0c,
  0xbb3c0c,
  0xd85210,
  0xee6e18,
  0xf88c26,
  0xfca83a,
  0xfdc45a,
  0xfee08a,
  0xfff4cc,
}

#assert(len(PALETTE_COLORS) == shared.MAX_PALETTE - FIXED_COLORS)
#assert(len(PALETTE_SMALL) == SMALL_PALETTE - FIXED_COLORS)

palette_size :: proc(choice: shared.Palette_Choice) -> int {
  switch choice {
  case .Full:
    return shared.MAX_PALETTE
  case .Small:
    return SMALL_PALETTE
  case .Off:
    return FIXED_COLORS
  }
  return 0
}

@(private)
palette_fill :: proc(c: ^Context, choice: shared.Palette_Choice) {
  slow := c.tick * SLOW_STEPS_PER_SECOND / shared.TICKS_PER_SECOND
  fast := c.tick * FAST_STEPS_PER_SECOND / shared.TICKS_PER_SECOND
  for color, index in FIXED {
    code := color
    if index < FAST_FIRE {
      code = FIXED[(index + slow) % shared.FIRE_COLORS]
    } else if index < FLAME_COLORS {
      code = FIXED[FAST_FIRE + (index + fast) % shared.FIRE_COLORS]
    }
    append(&c.stage.palette, bytes_of(code))
  }
  c.stage.palette_fixed = FIXED_COLORS
  switch choice {
  case .Full:
    for code in PALETTE_COLORS {
      append(&c.stage.palette, bytes_of(code))
    }
  case .Small:
    for code in PALETTE_SMALL {
      append(&c.stage.palette, bytes_of(code))
    }
  case .Off:
  }
}

@(private = "file")
bytes_of :: proc(code: u32) -> [3]u8 {
  return {u8(code >> 16), u8(code >> 8), u8(code)}
}

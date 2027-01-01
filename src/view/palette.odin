package view

import "core:math/linalg"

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

@(private, rodata)
FIREFLY_COLORS := [?]u32 {
  0x39402a,
  0x454e2a,
  0x525f2e,
  0x535e46,
  0x626e37,
  0x71803a,
  0x7a8947,
  0x8a9c55,
  0x9aae5e,
  0xb6be55,
  0xa8c36d,
  0xbdd974,
  0xd3e163,
  0xd4ee8b,
  0xeefa72,
  0xf0fca1,
}

@(private, rodata)
GHOST_COLORS := [?]u32 {
  0x10307a,
  0x8799bb,
  0x2960bb,
  0x3d80dc,
  0x5094ea,
  0x66a8f4,
  0x9acdfd,
  0x2b3954,
  0x34487a,
  0x3f506f,
  0x4a5f88,
  0x4a6cb0,
  0xa2aec4,
  0x5a7cba,
  0x6e86b4,
  0x86a4d4,
}

@(private, rodata)
BLOOD_COLORS := [?]u32 {
  0x1c0505,
  0x2c0706,
  0x3c0908,
  0x4c0b0a,
  0x5e0d0c,
  0x720f0e,
  0x8a1512,
  0xa62019,
}

@(private = "file")
GRAY_LIGHT :: [2]int{0x36, 0x80}
@(private = "file")
GRAY_SPREAD :: 0x0b
@(private = "file")
WARMEST_FROM :: 0x60
@(private = "file")
PALEST_FROM :: 0xac
@(private = "file")
PALEST_SPREAD :: 0x30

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
palette_fill :: proc(c: ^Context, choice: shared.Palette_Choice, fireflies, ghost, blood: bool) {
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
    greens, blues, reds, grays := 0, 0, 0, 0
    for code in PALETTE_COLORS {
      color := bytes_of(code)
      if fireflies && greens < len(FIREFLY_COLORS) && color_is_palest(color) {
        color = bytes_of(FIREFLY_COLORS[greens])
        greens += 1
      } else if ghost && blues < len(GHOST_COLORS) && color_is_warmest(color) {
        blues += 1
        continue
      } else if blood && reds < len(BLOOD_COLORS) && color_is_gray(color) {
        grays += 1
        if grays % 2 == 0 {
          color = bytes_of(BLOOD_COLORS[reds])
          reds += 1
        }
      }
      append(&c.stage.palette, color)
    }
    for code in GHOST_COLORS[:blues] {
      append(&c.stage.palette, bytes_of(code))
    }
    c.stage.palette_ghost = blues
  case .Small:
    for code in PALETTE_SMALL {
      append(&c.stage.palette, bytes_of(code))
    }
  case .Off:
  }
}

@(private = "file")
color_is_palest :: proc(color: [3]u8) -> bool {
  low, high := linalg.min(color), linalg.max(color)
  is_green := int(color.r) + int(color.b) < 2 * int(color.g)
  return low >= PALEST_FROM && high - low < PALEST_SPREAD && !is_green
}

@(private = "file")
color_is_gray :: proc(color: [3]u8) -> bool {
  low, high := int(linalg.min(color)), int(linalg.max(color))
  return low >= GRAY_LIGHT[0] && high <= GRAY_LIGHT[1] && high - low <= GRAY_SPREAD
}

@(private = "file")
color_is_warmest :: proc(color: [3]u8) -> bool {
  return int(color.r) - int(color.b) >= WARMEST_FROM
}

@(private = "file")
bytes_of :: proc(code: u32) -> [3]u8 {
  return {u8(code >> 16), u8(code >> 8), u8(code)}
}

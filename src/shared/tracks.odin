package shared

TRACK_COLUMNS :: 48
TRACK_ROWS :: 104
TRACK_MIDDLE :: [2]int{24, 48}
TRACK_HEXES :: TRACK_COLUMNS * TRACK_ROWS
TRACK_PRINTS :: 4
TRACK_TEXELS :: TRACK_PRINTS / 2
TRACK_SIZE :: [2]int{TRACK_COLUMNS * TRACK_TEXELS, TRACK_ROWS}

Track_Print :: struct {
  mark:  u8,
  depth: u8,
}

Tracks :: struct {
  power:  f32,
  prints: [TRACK_HEXES][TRACK_PRINTS]Track_Print,
}

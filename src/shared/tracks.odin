package shared

TRACK_COLUMNS :: 63
TRACK_ROWS :: 128
TRACK_MIDDLE :: [2]int{24, 72}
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

package shared

Scene_Id :: enum u8 {
  Camp = 0,
}

Mood :: enum u8 {
  Day,
  Dusk,
  Night,
  Morning,
}

Weather :: enum u8 {
  Clear,
  Overcast,
  Rain,
  Storm,
}

Weather_Choice :: enum u8 {
  Automatic = 0,
  Clear     = 1,
  Overcast  = 2,
  Rain      = 3,
  Storm     = 4,
}

Palette_Choice :: enum u8 {
  Full,
  Small,
  Off,
}

Rate_Choice :: enum u8 {
  Rate_10,
  Rate_5,
  Rate_15,
  Rate_30,
}

@(rodata)
RATES := [Rate_Choice]int {
  .Rate_10 = 10,
  .Rate_5  = 5,
  .Rate_15 = 15,
  .Rate_30 = 30,
}

Resolution :: enum u8 {
  Normal,
  Fine,
  Coarse,
}

Feature :: enum u8 {
  Shadows,
  Occlusion,
  Dither,
  See_Through,
}

Features :: bit_set[Feature;u32]

ALL_FEATURES :: ~Features{}

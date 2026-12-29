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

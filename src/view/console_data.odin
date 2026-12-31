package view

CONSOLE_GLASS :: [2]f32{10, 150}
CONSOLE_DIAL :: [2]f32{43, 45}
CONSOLE_POINTS_LABEL :: [2]f32{84, 6}
CONSOLE_SHELLS_LABEL :: [2]f32{84, 55}
CONSOLE_LIP :: Box{{0, 90}, {160, 10}}
CONSOLE_BOTTOM_LIP :: Box{{0, 0}, {160, 6}}
CONSOLE_SWEEP :: [2]f32{195, -15}

@(rodata)
CONSOLE_BUTTONS := [?][2]f32 {
  {8, 10},
  {82, 10},
  {8, 35},
  {82, 35},
  {8, 60},
  {82, 60},
  {8, 85},
  {82, 85},
}

@(rodata)
CONSOLE_LAMPS := [?][2]f32 {
  {87, 20},
  {104, 20},
  {121, 20},
  {138, 20},
  {87, 36},
  {104, 36},
  {121, 36},
  {138, 36},
}

@(rodata)
CONSOLE_SHELLS := [?][2]f32{{88, 69}, {120, 69}}

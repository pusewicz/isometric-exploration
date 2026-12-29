package view

CONSOLE_SHEET :: [2]f32{160, 360}
CONSOLE_GLASS :: [2]f32{10, 150}
CONSOLE_DIAL :: [2]f32{43, 45}
CONSOLE_BUTTON :: [2]f32{70, 22}
CONSOLE_LAMP :: [2]f32{13, 13}
CONSOLE_SHELL :: [2]f32{30, 13}
CONSOLE_POINTS_LABEL :: [2]f32{84, 6}
CONSOLE_SHELLS_LABEL :: [2]f32{84, 55}
CONSOLE_TOP :: Box{{0, 0}, {160, 100}}
CONSOLE_SEGMENT :: Box{{0, 110}, {160, 40}}
CONSOLE_BOTTOM :: Box{{0, 160}, {160, 112}}
CONSOLE_LIP :: Box{{0, 90}, {160, 10}}
CONSOLE_BOTTOM_LIP :: Box{{0, 160}, {160, 6}}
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

@(rodata)
CONSOLE_BUTTON_STATES := [?][2]f32{{0, 274}, {72, 274}}

@(rodata)
CONSOLE_LAMP_STATES := [?][2]f32{{0, 346}, {14, 346}, {28, 346}}

@(rodata)
CONSOLE_SHELL_STATES := [?][2]f32{{44, 346}, {76, 346}}

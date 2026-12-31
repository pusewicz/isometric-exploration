package shared

PROMPT_LIMIT :: 20

Action :: enum u8 {
  Up,
  Down,
  Left,
  Right,
  Primary,
  Menu,
  Center,
  Time,
  Turn,
  Reload,
  End_Turn,
  Say,
}

Actions :: bit_set[Action;u32]

Order :: distinct u32

NO_ORDER :: Order(0)

Input :: struct {
  move:    [2]f32,
  pan:     [2]f32,
  drag:    [2]f32,
  turn:    [2]f32,
  zoom:    f32,
  held:    Actions,
  pressed: Actions,
  order:   Order,
}

Device :: enum u8 {
  Keyboard,
  Gamepad,
}

Prompt :: struct {
  name:          [dynamic; PROMPT_LIMIT]u8,
  position_name: [dynamic; PROMPT_LIMIT]u8,
}

package shared

TICKS_PER_SECOND :: 60
BOT_LIMIT_SECONDS :: 900
BOT_LIMIT_TICKS :: BOT_LIMIT_SECONDS * TICKS_PER_SECOND
TICK_SECONDS :: 1.0 / TICKS_PER_SECOND

Assets :: struct {
  picture: Picture_Assets,
  sounds:  [][]u8,
  names:   []string,
}

Memory_Block :: struct {
  size:   int,
  align:  int,
  layout: u64,
}

Status :: struct {
  seed:          u64,
  tick:          u64,
  hash:          u64,
  valid:         bool,
  bot_finished:  bool,
  save_revision: int,
}

View_Pointer :: struct {
  position: [2]f32,
  inside:   bool,
  down:     bool,
  clicked:  bool,
  runs:     bool,
}

Overlay :: enum u8 {
  Sliders,
  Times,
  Fps,
}

Overlays :: bit_set[Overlay;u8]

View_Input :: struct {
  seconds:       f32,
  tick_fraction: f32,
  pressed:       Actions,
  device:        Device,
  prompts:       [Action]Prompt,
  captured:      bool,
  interrupted:   bool,
  tweaks:        ^Tweaks,
  overlays:      Overlays,
  physics:       Physics,
  pointer:       View_Pointer,
  pan:           [2]f32,
  drag:          [2]f32,
  scenes:        ^[Scene_Id]Scene_Assets,
  touch:         bool,
  screen_fixed:  bool,
  online:        Online_Status,
  starting:      bool,
  asking:        bool,
  typed:         Typed,
  erased:        int,
  pasted:        bool,
}

Typed :: [dynamic; TEXT_SETTING_BYTES]u8

Save_Format :: struct {
  version: u32,
  size:    int,
  layout:  u64,
}

Online_State :: enum u8 {
  Alone,
  Joining,
  Playing,
  Refused,
  Lost,
}

Online_Refusal :: enum u8 {
  None,
  Version,
  Name,
  Name_Taken,
  Character,
  Full,
  Server_Old,
}

Online_Status :: struct {
  state:   Online_State,
  refusal: Online_Refusal,
}

Api :: struct {
  assets:      Assets,
  game:        Memory_Block,
  view:        Memory_Block,
  save:        Save_Format,
  game_init:   proc(game: rawptr, seed: u64),
  game_step:   proc(game: rawptr, input: Input),
  game_bot:    proc(game: rawptr) -> Input,
  game_status: proc(game: rawptr) -> Status,
  game_save:   proc(game: rawptr, data: []u8),
  game_load:   proc(game: rawptr, version: u32, data: []u8) -> bool,
  game_join:   proc(game: rawptr, name: string, character: int),
  game_online: proc(game: rawptr) -> Online_Status,
  game_send:   proc(game: rawptr, data: []u8) -> []u8,
  game_take:   proc(game: rawptr, data: []u8) -> bool,
  game_say:    proc(game: rawptr, text: string) -> bool,
  view_init:   proc(view, game: rawptr),
  view_update: proc(view, game: rawptr, input: View_Input, settings: ^Settings, frame: ^Frame),
}

api_layout :: proc() -> u64 {
  return layout_hash(Api)
}

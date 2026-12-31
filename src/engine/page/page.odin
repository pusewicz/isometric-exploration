#+build js
package page

foreign import page "page"

@(default_calling_convention = "contextless")
foreign page {
  page_canvas_size :: proc(size: ^[2]i32) ---
  page_option :: proc(name: string, missing: f64) -> f64 ---
  page_full_screen :: proc(on: bool) ---
  page_load_scene :: proc(scene: i32, name: string) ---
  page_load_part :: proc(scene: i32, name: string, part: i32, part_name: string) ---
  page_show_loading :: proc(on: bool) ---
  page_hide_pointer :: proc(hidden: bool) ---
  page_touch :: proc() -> bool ---
  page_upright :: proc() -> bool ---
  page_screen_fixed :: proc() -> bool ---
  page_languages :: proc(data: []u8) -> i32 ---
  page_fail :: proc(message: string) ---
  page_report :: proc(message: string) ---
  page_store :: proc(name: string, data: []u8) ---
  page_stored :: proc(name: string, data: []u8) -> i32 ---
  page_sound_name :: proc(sound: i32, name: string) ---
  page_sound_volume :: proc(master: f32, effects: f32, music: f32, interface: f32) ---
  page_sound_paused :: proc(group: i32, paused: bool) ---
  page_sound_active :: proc(active: bool) ---
  page_sound_play :: proc(sound: i32, group: i32, gain: f32, pan: f32, pitch: f32) ---
  page_loops_begin :: proc() ---
  page_loop :: proc(handle: i32, sound: i32, group: i32, gain: f32, pan: f32, pitch: f32) ---
  page_loops_end :: proc() ---
  page_socket_open :: proc(server: string) -> bool ---
  page_socket_state :: proc() -> i32 ---
  page_socket_send :: proc(data: []u8) ---
  page_socket_close :: proc() ---
  page_join_ask :: proc(name: string, character: i32, server: string) ---
  page_join_asking :: proc() -> bool ---
  page_invited :: proc() -> bool ---
  page_say_ask :: proc(letters: i32) ---
  page_join_result :: proc(state: i32, refusal: i32) ---
}

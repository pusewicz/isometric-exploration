#+build js
package audio

import "core:strings"

import "../../shared"
import "engine:page"

Audio :: struct {
  paused: bit_set[shared.Sound_Group],
  active: bool,
}

audio_set_names :: proc(audio: ^Audio, names: []string) {
  for name, index in names {
    page.page_sound_name(i32(index), strings.to_lower(name, context.temp_allocator))
  }
}

audio_update :: proc(audio: ^Audio, sounds: []shared.Sound_Request, loops: []shared.Loop_Request) {
  for request in sounds {
    page.page_sound_play(
      i32(request.sound),
      i32(request.group),
      request.gain,
      request.pan,
      request.pitch,
    )
  }
  page.page_loops_begin()
  for loop in loops {
    page.page_loop(
      i32(loop.handle),
      i32(loop.sound),
      i32(loop.group),
      loop.gain,
      loop.pan,
      loop.pitch,
    )
  }
  page.page_loops_end()
}

audio_set_volume :: proc(audio: ^Audio, master: f32, groups: [shared.Sound_Group]f32) {
  page.page_sound_volume(master, groups[.Effects], groups[.Music], groups[.Interface])
}

audio_set_paused :: proc(audio: ^Audio, paused: bit_set[shared.Sound_Group]) {
  if paused == audio.paused {
    return
  }
  for group in shared.Sound_Group {
    page.page_sound_paused(i32(group), group in paused)
  }
  audio.paused = paused
}

audio_set_output_active :: proc(audio: ^Audio, active: bool) {
  if active != audio.active {
    audio.active = active
    page.page_sound_active(active)
  }
}

#+build !js
#+build !freestanding
package view

import "core:testing"

@(test)
each_sound_is_a_wave_or_flac_file_with_a_length :: proc(t: ^testing.T) {
  for file, sound in SOUNDS {
    testing.expectf(t, len(file) > 1000, "%v is empty", sound)
    if string(file[:4]) == "fLaC" {
      frames := int(file[21] & 15) << 32
      frames |= int(file[22]) << 24 | int(file[23]) << 16 | int(file[24]) << 8 | int(file[25])
      testing.expectf(t, frames > 0, "%v has no length", sound)
      continue
    }
    testing.expectf(t, string(file[:4]) == "RIFF", "%v is not a wave or FLAC file", sound)
    size := int(file[4]) | int(file[5]) << 8 | int(file[6]) << 16 | int(file[7]) << 24
    testing.expectf(t, size + 8 == len(file), "%v has a wrong size", sound)
  }
}

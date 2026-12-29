#+build !js
#+build !freestanding
package view

import "core:testing"

@(test)
each_sound_is_a_whole_wave_file :: proc(t: ^testing.T) {
  for file, sound in SOUNDS {
    testing.expectf(t, len(file) > 1000, "%v is empty", sound)
    testing.expectf(t, string(file[:4]) == "RIFF", "%v is not a wave file", sound)
    size := int(file[4]) | int(file[5]) << 8 | int(file[6]) << 16 | int(file[7]) << 24
    testing.expectf(t, size + 8 == len(file), "%v has a wrong size", sound)
  }
}

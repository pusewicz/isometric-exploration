package shared

MAX_KNOBS :: 256
MAX_TWEAKS :: 512

@(private = "file")
KNOB_SEED :: 0xcbf29ce484222325
@(private = "file")
KNOB_PRIME :: 0x100000001b3

Knob :: struct {
  key:     u64,
  group:   string,
  name:    string,
  value:   f32,
  initial: f32,
  low:     f32,
  high:    f32,
}

Tweak :: struct {
  key:   u64,
  value: f32,
}

Tweaks :: struct {
  entries: [dynamic; MAX_TWEAKS]Tweak,
}

knob_key :: proc(group, name: string) -> u64 {
  hash := u64(KNOB_SEED)
  for text in ([2]string{group, name}) {
    for index in 0 ..< len(text) {
      hash = (hash ~ u64(text[index])) * KNOB_PRIME
    }
    hash = (hash ~ 0xff) * KNOB_PRIME
  }
  return hash
}

tweaks_find :: proc(tweaks: ^Tweaks, key: u64) -> (value: f32, ok: bool) {
  if tweaks == nil {
    return 0, false
  }
  for entry in tweaks.entries {
    if entry.key == key {
      return entry.value, true
    }
  }
  return 0, false
}

tweaks_set :: proc(tweaks: ^Tweaks, key: u64, value: f32) -> bool {
  for &entry in tweaks.entries {
    if entry.key == key {
      entry.value = value
      return true
    }
  }
  return append(&tweaks.entries, Tweak{key, value}) == 1
}

tweaks_remove :: proc(tweaks: ^Tweaks, key: u64) {
  for entry, index in tweaks.entries {
    if entry.key == key {
      unordered_remove(&tweaks.entries, index)
      return
    }
  }
}

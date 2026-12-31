package game

import "../shared"

SAVE_VERSION :: 1
@(private = "file")
SAVE_WORDS :: 32

Save :: struct {
  clock:   u64,
  weather: u32,
  facts:   Facts,
}

#assert(size_of(Save) <= SAVE_WORDS * size_of(u64))

@(private = "file", rodata)
SAVE_STEPS := [SAVE_VERSION]shared.Save_Step{{size = size_of(Save)}}

@(private)
save_change :: proc(state: ^State) {
  state.save.clock = u64(moment_now(state))
  state.save_revision += 1
}

save_write :: proc(state: ^State, data: []u8) {
  copy(data, ([^]u8)(&state.save)[:size_of(Save)])
}

save_read :: proc(state: ^State, version: u32, data: []u8) -> bool {
  words: [SAVE_WORDS]u64
  shared.save_upgrade(SAVE_STEPS[:], version, data, words[:]) or_return
  state.save = (^Save)(&words)^
  state.save.facts &= ALL_FACTS
  if !state.pinned && state.save.clock < TIME_LIMIT {
    moment_set(state, int(state.save.clock))
  }
  if !state.pinned && state.save.weather < len(shared.Weather_Choice) {
    state.sky.choice = shared.Weather_Choice(state.save.weather)
    weather_settle(state)
  }
  return true
}

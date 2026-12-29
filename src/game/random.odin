package game

Random :: struct {
  state: u64,
}

random_next :: proc(random: ^Random) -> u32 {
  random.state += 0x9e3779b97f4a7c15
  value := random.state
  value = (value ~ (value >> 30)) * 0xbf58476d1ce4e5b9
  value = (value ~ (value >> 27)) * 0x94d049bb133111eb
  return u32((value ~ (value >> 31)) >> 32)
}

random_below :: proc(random: ^Random, count: int) -> int {
  assert(count > 0)
  return int(u64(random_next(random)) * u64(count) >> 32)
}

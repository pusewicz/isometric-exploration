package gpu

MAX_SLOTS :: 16

Slots :: struct {
  linear: bit_set[0 ..< MAX_SLOTS],
  arrays: bit_set[0 ..< MAX_SLOTS],
  vertex: bit_set[0 ..< MAX_SLOTS],
}

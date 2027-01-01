package shared

MAX_DROPS :: 128
MAX_LANDINGS :: 64
LIQUID_CUSTOM :: 50

Drop :: struct {
  at:       [3]f32,
  velocity: [3]f32,
  radius:   f32,
  bounces:  int,
}

Landing :: struct {
  at:       [3]f32,
  normal:   [3]f32,
  velocity: [3]f32,
  radius:   f32,
}

Spill_Wall :: struct {
  low:  [3]f32,
  high: [3]f32,
}

Spill :: struct {
  flying:   [dynamic; MAX_DROPS]Drop,
  landings: [dynamic; MAX_LANDINGS]Landing,
}

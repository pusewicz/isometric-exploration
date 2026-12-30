package view

import "core:slice"

import "../game"
import "../protocol"
import "../shared"

@(private)
MAX_NAMES :: 40
@(private = "file")
NAME_COLOR :: shared.Color{0.62, 0.88, 0.80, 1}

@(private)
Guests :: [protocol.MAX_PLAYERS]bool

@(private)
guests_of :: proc(rules: ^game.State) -> (present: Guests) {
  for index in 0 ..< rules.guest_slots {
    present[index] = rules.guests[index].activity != .Away
  }
  return present
}

@(private = "file")
Named :: struct {
  id:   game.Actor_Id,
  away: f32,
}

@(private)
names_draw :: proc(rules: ^game.State, eye: ^Eye, areas: ^Areas, frame: ^shared.Frame) {
  if eye.bent {
    return
  }
  named: [dynamic; protocol.MAX_PLAYERS]Named
  for index in len(game.Actor_Id) ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    guest := game.guest_at(rules, id)
    if guest.activity == .Away ||
       len(game.guest_name(rules, id)) == 0 ||
       !game.is_near_camera(rules, guest.hex) {
      continue
    }
    offset := game.actor_place(guest) - rules.camera.value
    append(&named, Named{id, offset.x * offset.x + offset.y * offset.y})
  }
  slice.sort_by(named[:], proc(a, b: Named) -> bool {
    return a.away < b.away if a.away != b.away else a.id < b.id
  })
  for name in named[:min(len(named), MAX_NAMES)] {
    text := string(game.guest_name(rules, name.id)[:])
    label_draw(frame, areas, head_of(rules, eye, name.id), text, NAME_COLOR, side = .Above)
  }
}

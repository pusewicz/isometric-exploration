package game

@(private = "file")
HASH_SEED :: 0xcbf29ce484222325
@(private = "file")
HASH_PRIME :: 0x100000001b3

state_hash :: proc(state: ^State) -> u64 {
  hash := u64(HASH_SEED)
  add(&hash, state.tick)
  add(&hash, state.random.state)
  add(&hash, u64(state.exhibit))
  add(&hash, u64(state.mood))
  add(&hash, u64(state.palette))
  add(&hash, u64(state.rate))
  add(&hash, u64(state.resolution))
  add(&hash, u64(transmute(u32)state.features))
  add(&hash, u64(state.panel))
  add(&hash, u64(state.row))
  add(&hash, u64(state.changes))
  add(&hash, u64(state.orders))
  add(&hash, u64(state.idle_ticks))
  add(&hash, state.fidget_at)
  add(&hash, state.flare_until)
  add(&hash, u64(state.lamp_on))
  add(&hash, u64(state.camera.follows))
  for place in state.camera.target {
    add(&hash, u64(transmute(u32)place))
  }
  for count in state.uses {
    add(&hash, u64(count))
  }
  for &actor in state.actors {
    add_actor(&hash, &actor)
  }
  add(&hash, u64(state.save.mood))
  return hash
}

@(private = "file")
add_actor :: proc(hash: ^u64, actor: ^Actor) {
  add(hash, u64(hex_index(actor.hex)))
  add(hash, u64(actor.facing))
  add(hash, u64(actor.activity))
  add(hash, u64(actor.units))
  add(hash, u64(actor.stride))
  add(hash, u64(actor.wait))
  add(hash, u64(len(actor.path) - actor.at))
  if goal, ok := actor.goal.?; ok {
    add(hash, u64(hex_index(goal)) + 1)
  }
  if spot, ok := actor.spot.?; ok {
    add(hash, u64(spot) + 1)
  }
}

@(private = "file")
add :: proc(hash: ^u64, value: u64) {
  hash^ = (hash^ ~ value) * HASH_PRIME
}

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
  add(&hash, u64(state.day_start))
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
  add(&hash, state.alarm_until)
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
  add_fight(&hash, &state.fight)
  add_sky(&hash, &state.sky)
  add(&hash, state.save.clock)
  add(&hash, u64(state.save.weather))
  add(&hash, state.cat.random.state)
  add(&hash, state.cat.follow_until)
  add(&hash, u64(state.cat.pets))
  add(&hash, u64(state.station))
  add(&hash, state.strangers.random.state)
  add(&hash, u64(transmute(u32)state.save.facts))
  add(&hash, u64(state.dialog.open))
  add(&hash, u64(state.dialog.topic))
  add(&hash, u64(state.dialog.row))
  return hash
}

@(private = "file")
add_sky :: proc(hash: ^u64, sky: ^Sky) {
  add(hash, u64(sky.choice))
  add(hash, u64(sky.kind))
  add(hash, sky.random.state)
  add(hash, sky.change_at)
  add(hash, sky.strike_at)
  add(hash, u64(sky.strikes))
  add(hash, sky.strike.tick)
  strike := &sky.strike
  for value in ([?]f32{sky.clouds, sky.rain, sky.wind, sky.wetness, strike.away, strike.side}) {
    add(hash, u64(transmute(u32)value))
  }
}

@(private = "file")
add_fight :: proc(hash: ^u64, fight: ^Fight) {
  add(hash, u64(fight.on))
  add(hash, u64(fight.phase))
  add(hash, fight.random.state)
  add(hash, fight.comes_at)
  add(hash, u64(fight.turn))
  add(hash, u64(fight.points))
  add(hash, u64(fight.think))
  add(hash, fight.lost_at)
  add(hash, u64(transmute(u16)fight.hidden))
  add(hash, u64(fight.shots))
  add(hash, u64(fight.reloads))
  add(hash, u64(fight.wins))
  add(hash, u64(fight.losses))
  for start in fight.starts {
    add(hash, u64(hex_index(start.hex)))
    add(hash, u64(start.facing))
  }
  add(hash, u64(fight.shot.shooter))
  add(hash, u64(hex_index(fight.shot.from)))
  add(hash, u64(hex_index(fight.shot.target)))
  add(hash, u64(fight.shot.hit))
  add(hash, u64(fight.shot.damage))
  add(hash, fight.shot.tick)
}

@(private = "file")
add_actor :: proc(hash: ^u64, actor: ^Actor) {
  add(hash, u64(hex_index(actor.hex)))
  add(hash, u64(actor.facing))
  add(hash, u64(actor.activity))
  add(hash, u64(actor.units))
  add(hash, u64(actor.stride))
  add(hash, u64(actor.wait))
  add(hash, u64(actor.pets))
  add(hash, u64(actor.health))
  add(hash, u64(actor.shells))
  add(hash, u64(actor.steps - actor.at))
  if friend, ok := actor.talks.?; ok {
    add(hash, u64(friend) + 1)
  }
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

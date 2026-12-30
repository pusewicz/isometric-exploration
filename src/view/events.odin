package view

import "../game"

EVENT_LIMIT :: 32

Event :: struct {
  text:  Text,
  value: int,
}

Events :: struct {
  entries: [EVENT_LIMIT]Event,
  count:   int,
}

events_update :: proc(state: ^State, rules: ^game.State) {
  fight := &rules.fight
  events := &state.events
  if fight.phase == .Fighting && state.phase == .Quiet {
    event_add(events, .Fight_Starts)
  }
  if fight.reloads != state.reloads {
    event_add(events, .You_Reload if fight.turn == game.PLAYER else .Raider_Reloads)
  }
  if fight.shots != state.shots {
    mine := fight.shot.shooter == game.PLAYER
    if fight.shot.hit {
      event_add(events, .You_Hit if mine else .Raider_Hits, fight.shot.damage)
    } else {
      event_add(events, .You_Miss if mine else .Raider_Misses)
    }
  }
  if fight.wins != state.wins {
    event_add(events, .Raider_Falls)
  }
  if fight.losses != state.losses {
    event_add(events, .You_Fell)
  }
}

event_add :: proc(events: ^Events, text: Text, value := 0) {
  events.entries[events.count % EVENT_LIMIT] = {text, value}
  events.count += 1
}

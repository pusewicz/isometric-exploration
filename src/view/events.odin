package view

import "../game"
import "../protocol"
import "../shared"

EVENT_LIMIT :: 32

Event :: struct {
  text:  Text,
  value: int,
  name:  protocol.Name,
  words: protocol.Words,
}

Events :: struct {
  entries: [EVENT_LIMIT]Event,
  count:   int,
}

@(private = "file", rodata)
STATION_TEXTS := [game.Station]Text {
  .Off    = .Radio_Off,
  .Static = .Radio_Static,
  .Voice  = .Radio_Voice,
  .Tune   = .Radio_Tune,
}

@(private = "file", rodata)
FORECAST_TEXTS := [shared.Weather]Text {
  .Clear    = .Next_Clear,
  .Overcast = .Next_Overcast,
  .Rain     = .Next_Rain,
  .Storm    = .Next_Storm,
}

events_update :: proc(state: ^State, rules: ^game.State, online: shared.Online_Status) {
  fight := &rules.fight
  events := &state.events
  if online.state != state.online.state {
    #partial switch online.state {
    case .Playing:
      event_add(events, .Together_Joined)
    case .Lost:
      event_add(events, .Together_Lost)
    case .Refused:
      event_add(events, REFUSED_TEXTS[online.refusal])
    }
  }
  guests := guests_of(rules)
  joins, leaves := false, false
  for present, index in guests {
    joins |= present && !state.guests[index]
    leaves |= !present && state.guests[index]
  }
  if joins {
    event_add(events, .Person_Joins)
  }
  if leaves {
    event_add(events, .Person_Leaves)
  }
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
  if bunker_jams(state, rules) {
    event_add(events, .Door_Jams)
  }
  dialog_events(state, rules)
  if rules.uses[.Radio] != state.uses[.Radio] {
    event_add(events, STATION_TEXTS[rules.station])
    if rules.station == .Voice {
      event_add(events, FORECAST_TEXTS[game.weather_forecast(rules)])
    }
  }
}

event_add :: proc(events: ^Events, text: Text, value := 0) {
  event_put(events, {text = text, value = value})
}

event_put :: proc(events: ^Events, event: Event) {
  events.entries[events.count % EVENT_LIMIT] = event
  events.count += 1
}

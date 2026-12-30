package main

import "core:log"

import "../protocol"
import "../shared"

Online :: struct {
  link:   Link,
  status: shared.Online_Status,
  asked:  bool,
  joined: bool,
  asking: bool,
}

Link_State :: enum u8 {
  Closed,
  Opening,
  Open,
}

online_is_playing :: proc(app: ^App) -> bool {
  return app.online.status.state == .Playing
}

online_join :: proc(app: ^App) {
  online_leave(app, {})
  online := &app.online
  online.asked = true
  online.status = {.Joining, .None}
  if !protocol.name_is_valid(shared.text_of(&app.settings.name)) {
    online_leave(app, {.Refused, .Name})
    return
  }
  if !link_open(&online.link, shared.text_of(&app.settings.server)) {
    online_leave(app, {.Lost, .None})
  }
}

online_leave :: proc(app: ^App, status: shared.Online_Status) {
  online := &app.online
  link_close(&online.link)
  if online.joined {
    m := &app.module
    m.api.game_init(m.game, app.options.seed)
    restore_game(app)
    app.clock = {}
  }
  online.asked = false
  online.joined = false
  online.status = status
}

online_update :: proc(app: ^App) {
  online := &app.online
  if !online.asked {
    return
  }
  m := &app.module
  link_update(app, &online.link)
  if !online.joined {
    switch link_state(&online.link) {
    case .Opening:
      return
    case .Closed:
      online_leave(app, {.Lost, .None})
      return
    case .Open:
    }
    online_begin(app)
    m.api.game_join(m.game, shared.text_of(&app.settings.name), app.settings.character)
    online.joined = true
  }
  status := m.api.game_online(m.game)
  if status.state != .Joining && status.state != .Playing {
    online_leave(app, status if status.state == .Refused else {.Lost, .None})
    return
  }
  online.status = status
  if link_state(&online.link) != .Open {
    online_leave(app, {.Lost, .None})
    return
  }
  for {
    buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
    data := m.api.game_send(m.game, buffer[:])
    if len(data) == 0 {
      return
    }
    link_send(&online.link, data)
  }
}

online_take :: proc(app: ^App, data: []u8) {
  m := &app.module
  if app.online.joined && !m.api.game_take(m.game, data) {
    log.error("The server sent a message that the game cannot read")
    link_close(&app.online.link)
  }
}

online_request :: proc(app: ^App) {
  switch app.frame.online {
  case .None:
  case .Join:
    online_ask(app)
  case .Leave:
    online_leave(app, {})
  case .Say:
    online_ask_words(app)
  }
  if app.frame.said.size > 0 {
    m := &app.module
    m.api.game_say(m.game, shared.text_of(&app.frame.said))
  }
}

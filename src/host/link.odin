#+build !js
package main

import "core:log"
import "core:net"
import "core:strings"
import "core:sync"
import "core:thread"

import "../protocol"
import "engine:websocket"

@(private = "file")
Dial_State :: enum u8 {
  Waiting,
  Done,
  Dropped,
}

Dial :: struct {
  state:  Dial_State,
  server: string,
  socket: net.TCP_Socket,
  fault:  string,
}

Link :: struct {
  dial:       ^Dial,
  connection: websocket.Connection,
}

link_open :: proc(link: ^Link, server: string) -> bool {
  if _, ok := websocket.address_parse(server); !ok {
    return false
  }
  dial := new(Dial)
  dial.server = strings.clone(server)
  link.dial = dial
  return thread.create_and_start_with_data(dial, dial_run, self_cleanup = true) != nil
}

@(private = "file")
dial_run :: proc(data: rawptr) {
  dial := (^Dial)(data)
  address, _ := websocket.address_parse(dial.server)
  socket, fault := websocket.dial(address)
  dial.socket = socket
  dial.fault = strings.clone(fault)
  if sync.atomic_exchange(&dial.state, .Done) == .Dropped {
    dial_destroy(dial, keep_socket = false)
  }
}

@(private = "file")
dial_destroy :: proc(dial: ^Dial, keep_socket: bool) {
  if dial.fault == "" && !keep_socket {
    net.close(dial.socket)
  }
  delete(dial.server)
  delete(dial.fault)
  free(dial)
}

link_state :: proc(link: ^Link) -> Link_State {
  if link.dial != nil {
    return .Opening
  }
  switch link.connection.state {
  case .Closed:
    return .Closed
  case .Greeting:
    return .Opening
  case .Open:
    return .Open
  }
  return .Closed
}

link_update :: proc(app: ^App, link: ^Link) {
  if link.dial != nil {
    if sync.atomic_load(&link.dial.state) != .Done {
      return
    }
    dial := link.dial
    link.dial = nil
    if dial.fault == "" {
      address, _ := websocket.address_parse(dial.server)
      websocket.greet(&link.connection, dial.socket, address.host)
    } else {
      log.errorf("Cannot reach the server: %s", dial.fault)
    }
    dial_destroy(dial, keep_socket = true)
  }
  websocket.update(&link.connection)
  if !app.online.joined {
    return
  }
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  for data in websocket.next_message(&link.connection, buffer[:]) {
    online_take(app, data)
  }
}

link_send :: proc(link: ^Link, data: []u8) {
  websocket.send_message(&link.connection, data)
}

link_close :: proc(link: ^Link) {
  if link.dial != nil {
    if sync.atomic_exchange(&link.dial.state, .Dropped) == .Done {
      dial_destroy(link.dial, keep_socket = false)
    }
    link.dial = nil
  }
  websocket.close(&link.connection)
}

online_ask :: proc(app: ^App) {
  online_join(app)
}

online_ask_words :: proc(app: ^App) {
}

online_begin :: proc(app: ^App) {
  session_close(&app.session)
}

restore_game :: proc(app: ^App) {
  user_data_load_game(&app.user_data, &app.module)
  app.save_revision = app.module.api.game_status(app.module.game).save_revision
}

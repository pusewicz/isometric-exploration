package main

import "core:net"
import "core:testing"
import "core:time"

import "../game"
import "../protocol"
import "engine:websocket"

@(private = "file")
Player :: struct {
  link:   websocket.Connection,
  rules:  game.State,
  joined: bool,
}

@(private = "file")
player_make :: proc(
  t: ^testing.T,
  server: ^Server,
  name: string,
  character: game.Character,
) -> ^Player {
  endpoint, _ := net.bound_endpoint(server.listener)
  socket, error := net.dial_tcp(net.Endpoint{net.IP4_Loopback, endpoint.port})
  testing.expect(t, error == nil)
  player := new(Player)
  testing.expect(t, websocket.greet(&player.link, socket, "localhost"))
  game.state_init(&player.rules, 5)
  player.rules.sky.kind = .Rain if character == .Diver else .Storm
  game.online_join(&player.rules, name, u32(character))
  return player
}

@(private = "file")
player_step :: proc(t: ^testing.T, player: ^Player) {
  websocket.update(&player.link)
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  for data in websocket.next_message(&player.link, buffer[:]) {
    testing.expect(t, game.online_receive(&player.rules, data))
  }
  if player.link.state == .Open {
    data: [protocol.CLIENT_MESSAGE_LIMIT]u8
    for {
      message := game.online_send(&player.rules, data[:])
      if len(message) == 0 {
        break
      }
      websocket.send_message(&player.link, message)
    }
  }
  game.state_step(&player.rules, {})
}

@(private = "file")
run :: proc(t: ^testing.T, server: ^Server, players: []^Player, ticks: int) {
  for _ in 0 ..< ticks {
    server_tick(server)
    for player in players {
      player_step(t, player)
    }
    free_all(context.temp_allocator)
    time.sleep(time.Millisecond / 2)
  }
}

@(test)
two_players_see_each_other_walk :: proc(t: ^testing.T) {
  server := new(Server)
  defer free(server)
  game.server_init(&server.rules, 3)
  if !testing.expect(t, server_listen(server, 0)) {
    return
  }
  defer net.close(server.listener)
  ada := player_make(t, server, "Ada", .Diver)
  defer free(ada)
  bo := player_make(t, server, "Bo", .Courier)
  defer free(bo)
  players := [?]^Player{ada, bo}
  run(t, server, players[:], 120)
  testing.expect(t, ada.rules.online.status.state == .Playing)
  testing.expect(t, bo.rules.online.status.state == .Playing)

  game.time_set(&server.rules, 22 * game.HOUR_TICKS)
  server.rules.sky.kind = .Storm
  server.rules.sky.change_at = max(u64)
  server.rules.sky.now = game.WEATHERS[.Storm]
  run(t, server, players[:], 120)
  testing.expect(t, server.rules.sky.strikes == 0)
  server.rules.sky.strike_at = server.rules.tick + 1
  run(t, server, players[:], 60)
  for player in players {
    testing.expect_value(t, player.rules.day_start, server.rules.day_start)
    testing.expect_value(t, player.rules.sky.kind, server.rules.sky.kind)
    testing.expect_value(t, player.rules.sky.now, server.rules.sky.now)
    testing.expect_value(t, player.rules.sky.strikes, 1)
    testing.expect_value(t, player.rules.sky.strike.away, server.rules.sky.strike.away)
    testing.expect(t, abs(int(player.rules.tick) - int(server.rules.tick)) < 30)
  }

  me := ada.rules.online.me
  start := game.guest_at(&bo.rules, me).hex
  testing.expect_value(t, start, ada.rules.actors[game.PLAYER].hex)
  goal, found := far_place(&server.rules, me)
  testing.expect(t, found)
  ada.rules.online.wanted = protocol.Walk{u32(game.hex_index(goal)), true}
  ran := false
  for _ in 0 ..< 20 {
    run(t, server, players[:], 60)
    ran |= game.guest_at(&bo.rules, me).activity == .Run
  }
  testing.expect(t, ran)
  testing.expect(t, goal != start)
  testing.expect_value(t, game.guest_at(&bo.rules, me).hex, goal)
  testing.expect_value(t, ada.rules.actors[game.PLAYER].hex, goal)
  testing.expect_value(t, string(game.guest_name(&bo.rules, me)[:]), "Ada")
  testing.expect_value(t, game.guest_at(&bo.rules, me).character, game.Character.Diver)

  testing.expect(t, game.online_say(&ada.rules, "Is anyone here?"))
  run(t, server, players[:], 60)
  testing.expect_value(t, ada.rules.online.hears, 1)
  testing.expect_value(t, bo.rules.online.hears, 1)
  heard := &bo.rules.online.heard[0]
  testing.expect_value(t, heard.who, me)
  testing.expect_value(t, string(heard.name[:]), "Ada")
  testing.expect_value(t, string(heard.words[:]), "Is anyone here?")
  testing.expect_value(t, ada.rules.online.heard[0].who, game.PLAYER)

  data: [protocol.CLIENT_MESSAGE_LIMIT]u8
  for _ in 0 ..< 10 {
    words, _ := protocol.words_make("Buy my rope")
    websocket.send_message(&ada.link, protocol.client_encode(protocol.Say{words}, data[:]))
  }
  bad: protocol.Words
  append(&bad, "a\nb")
  websocket.send_message(&ada.link, protocol.client_encode(protocol.Say{bad}, data[:]))
  run(t, server, players[:], 60)
  testing.expect(t, bo.rules.online.hears > 1 && bo.rules.online.hears <= 5)
  testing.expect(t, ada.rules.online.status.state == .Playing)

  twin := player_make(t, server, "Ada", .Drifter)
  defer free(twin)
  three := [?]^Player{ada, bo, twin}
  run(t, server, three[:], 60)
  testing.expect_value(
    t,
    twin.rules.online.status.refusal,
    type_of(twin.rules.online.status.refusal).Name_Taken,
  )

  websocket.close(&ada.link)
  run(t, server, players[1:], 60)
  testing.expect(t, game.guest_at(&bo.rules, me).activity == .Away)
  testing.expect(t, bo.rules.online.status.state == .Playing)
  websocket.close(&bo.link)
  run(t, server, nil, 5)
  for &seat in server.seats {
    testing.expect(t, seat.player == nil)
  }
}

@(private = "file")
far_place :: proc(rules: ^game.State, id: game.Actor_Id) -> (hex: game.Hex, ok: bool) {
  start := game.guest_at(rules, id).hex
  for index in 0 ..< game.COLUMNS * game.ROWS {
    hex = game.hex_at(index)
    distance := game.hex_distance(start, hex)
    path: game.Path
    if distance >= 5 &&
       distance <= 7 &&
       game.level_is_open(hex) &&
       !game.is_occupied(rules, hex, id) &&
       game.path_find(rules, start, hex, id, &path) {
      return hex, true
    }
  }
  return {}, false
}

package main

import "core:flags"
import "core:fmt"
import "core:log"
import "core:math/rand"
import "core:mem"
import "core:net"
import "core:os"
import "core:sys/posix"
import "core:time"

import "../game"
import "../protocol"
import "../shared"
import "engine:websocket"

MAX_CONNECTIONS :: protocol.MAX_PLAYERS + 32
REPORT_TICKS :: 10 * shared.TICKS_PER_SECOND
OTHER_FILES :: 32
HELLO_LIMIT :: 10 * time.Second
MESSAGES_PER_SECOND :: 20
MOST_LATE_TICKS :: shared.TICKS_PER_SECOND / 4
TICK :: time.Second / shared.TICKS_PER_SECOND

Options :: struct {
  port: int `usage:"Listen on this port. The default is 8020."`,
  seed: u64 `usage:"Start the camp with this seed. 0 selects a random one."`,
  hour: int `usage:"Start the camp at this hour of the day, from 0 to 23. The default is 10."`,
}

Seat :: struct {
  link:     websocket.Connection,
  player:   Maybe(game.Actor_Id),
  since:    time.Tick,
  messages: int,
  say_at:   u64,
  leaving:  bool,
}

Load :: struct {
  ticks:   int,
  spent:   time.Duration,
  longest: time.Duration,
  sent:    int,
}

Server :: struct {
  listener: net.TCP_Socket,
  rules:    game.State,
  seats:    [MAX_CONNECTIONS]Seat,
  load:     Load,
}

main :: proc() {
  context.logger = log.create_console_logger(.Info)
  defer log.destroy_console_logger(context.logger)
  options := Options {
    port = 8020,
    hour = game.START_HOUR,
  }
  flags.parse_or_exit(&options, os.args)
  if options.seed == 0 {
    options.seed = 1 + rand.uint64() % (game.PINNED_SEEDS - 1)
  }
  server, memory_error := new(Server)
  if memory_error != nil {
    log.error("There is no memory for the server")
    os.exit(1)
  }
  allow_connections()
  game.server_init(&server.rules, options.seed)
  game.time_set(&server.rules, clamp(options.hour, 0, game.DAY_HOURS - 1) * game.HOUR_TICKS)
  if !server_listen(server, options.port) {
    os.exit(1)
  }
  server_run(server)
}

@(private = "file")
allow_connections :: proc() {
  limit: posix.rlimit
  if posix.getrlimit(.NOFILE, &limit) != .OK {
    return
  }
  limit.rlim_cur = max(limit.rlim_cur, min(limit.rlim_max, MAX_CONNECTIONS + OTHER_FILES))
  if posix.setrlimit(.NOFILE, &limit) != .OK {
    log.warn("The system may refuse some connections: the limit of open files is low")
  }
}

server_listen :: proc(server: ^Server, port: int) -> bool {
  listener, error := net.listen_tcp({net.IP4_Any, port})
  if error != nil {
    log.errorf("Cannot listen on port %d: %v", port, error)
    return false
  }
  if blocking := net.set_blocking(listener, false); blocking != nil {
    log.errorf("Cannot prepare port %d: %v", port, blocking)
    return false
  }
  server.listener = listener
  log.infof("The camp is open on port %d, protocol %d", port, protocol.VERSION)
  return true
}

server_run :: proc(server: ^Server) {
  next := time.tick_now()
  for {
    start := time.tick_now()
    server_tick(server)
    load_add(server, time.tick_since(start))
    mem.free_all(context.temp_allocator)
    next = time.tick_add(next, TICK)
    now := time.tick_now()
    left := time.tick_diff(now, next)
    if left > 0 {
      time.sleep(left)
    } else if left < -MOST_LATE_TICKS * TICK {
      next = now
    }
  }
}

@(private = "file")
load_add :: proc(server: ^Server, spent: time.Duration) {
  load := &server.load
  load.ticks += 1
  load.spent += spent
  load.longest = max(load.longest, spent)
  if load.ticks < REPORT_TICKS {
    return
  }
  players := 0
  for &seat in server.seats {
    players += int(seat.player != nil)
    load.sent += seat.link.sent
    seat.link.sent = 0
  }
  if players > 0 {
    log.infof(
      "%d players, tick %.3f ms, longest %.3f ms, sent %.1f KB/s",
      players,
      time.duration_milliseconds(load.spent) / f64(load.ticks),
      time.duration_milliseconds(load.longest),
      f64(load.sent) * shared.TICKS_PER_SECOND / f64(load.ticks) / 1000,
    )
  }
  load^ = {}
}

server_tick :: proc(server: ^Server) {
  take_visitors(server)
  readable := seats_ready(server)
  for &seat, index in server.seats {
    seat_update(server, &seat, readable[index])
  }
  game.state_step(&server.rules, {})
  if server.rules.tick % shared.TICKS_PER_SECOND == 0 {
    for &seat in server.seats {
      seat.messages = 0
    }
  }
  if game.is_people_step(&server.rules) {
    snapshot: protocol.Server_Message = game.snapshot_take(&server.rules)
    send_to_players(server, &snapshot)
  }
}

@(private = "file")
take_visitors :: proc(server: ^Server) {
  for _ in 0 ..< MAX_CONNECTIONS {
    socket, _, error := net.accept_tcp(server.listener)
    if error != nil {
      return
    }
    seat: ^Seat
    for &candidate in server.seats {
      if candidate.link.state == .Closed && candidate.player == nil {
        seat = &candidate
        break
      }
    }
    if seat == nil {
      net.close(socket)
      continue
    }
    seat.since = time.tick_now()
    seat.messages = 0
    seat.say_at = 0
    seat.leaving = false
    websocket.accept(&seat.link, socket)
  }
}

@(private = "file")
seats_ready :: proc(server: ^Server) -> (readable: [MAX_CONNECTIONS]bool) {
  polls: [MAX_CONNECTIONS]posix.pollfd
  for &seat, index in server.seats {
    polls[index] = {
      fd     = posix.FD(seat.link.socket) if seat.link.state != .Closed else -1,
      events = {.IN},
    }
  }
  if posix.poll(raw_data(polls[:]), len(polls), 0) <= 0 {
    return {}
  }
  for poll, index in polls {
    readable[index] = poll.fd >= 0 && poll.revents != {}
  }
  return readable
}

@(private = "file")
seat_update :: proc(server: ^Server, seat: ^Seat, readable: bool) {
  websocket.update(&seat.link, readable)
  buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
  for !seat.leaving {
    data := websocket.next_message(&seat.link, buffer[:]) or_break
    seat.messages += 1
    message, ok := protocol.client_decode(data)
    if !ok || seat.messages > MESSAGES_PER_SECOND {
      websocket.close(&seat.link)
      break
    }
    switch &body in message {
    case protocol.Hello:
      seat_join(server, seat, &body)
    case protocol.Walk:
      if id, playing := seat.player.?; playing {
        game.guest_order(&server.rules, id, body.hex)
      }
    case protocol.Say:
      id, playing := seat.player.?
      if playing && game.guest_say(&server.rules, &body.words, &seat.say_at) {
        speech: protocol.Server_Message = protocol.Speech{u32(id), body.words}
        send_to_players(server, &speech)
      }
    }
  }
  late := seat.player == nil && time.tick_since(seat.since) > HELLO_LIMIT
  if seat.link.state != .Closed && (late || seat.leaving) {
    websocket.close(&seat.link)
  }
  if id, playing := seat.player.?; playing && seat.link.state == .Closed {
    game.guest_remove(&server.rules, id)
    seat.player = nil
    log.infof("Player %d left", int(id) - int(game.FIRST_GUEST) + 1)
  }
}

@(private = "file")
seat_join :: proc(server: ^Server, seat: ^Seat, hello: ^protocol.Hello) {
  if seat.player != nil {
    return
  }
  id, reason := game.guest_add(&server.rules, hello)
  if reason != .None {
    refusal: protocol.Server_Message = protocol.Refusal{reason, protocol.VERSION}
    send_to(seat, &refusal)
    seat.leaving = true
    log.infof("A visitor was refused: %v", reason)
    return
  }
  news: protocol.Server_Message = game.roster_of(&server.rules, id)
  send_to_players(server, &news)
  seat.player = id
  welcome: protocol.Server_Message = protocol.Welcome{protocol.VERSION, u32(id)}
  send_to(seat, &welcome)
  roster: protocol.Server_Message = game.roster_take(&server.rules)
  send_to(seat, &roster)
  snapshot: protocol.Server_Message = game.snapshot_full(&server.rules)
  send_to(seat, &snapshot)
  log.infof("Player %d joined", int(id) - int(game.FIRST_GUEST) + 1)
}

@(private = "file")
send_to :: proc(seat: ^Seat, message: ^protocol.Server_Message) {
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  data := protocol.server_encode(message, buffer[:])
  fmt.assertf(data != nil, "SERVER_MESSAGE_LIMIT is too small")
  websocket.send_message(&seat.link, data)
}

@(private = "file")
send_to_players :: proc(server: ^Server, message: ^protocol.Server_Message) {
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  data := protocol.server_encode(message, buffer[:])
  fmt.assertf(data != nil, "SERVER_MESSAGE_LIMIT is too small")
  frame: [protocol.SERVER_MESSAGE_LIMIT + websocket.LONGEST_HEADER]u8 = ---
  size, _ := websocket.frame_write(frame[:], .Binary, data)
  for &seat in server.seats {
    if seat.player != nil {
      websocket.send_frame(&seat.link, frame[:size])
    }
  }
}

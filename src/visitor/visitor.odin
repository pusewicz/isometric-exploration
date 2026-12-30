package main

import "core:flags"
import "core:fmt"
import "core:log"
import "core:math/rand"
import "core:mem"
import "core:os"
import "core:time"

import "../game"
import "../protocol"
import "../shared"
import "engine:websocket"

TICK :: time.Second / shared.TICKS_PER_SECOND
WALK_SHORTEST :: 1 * shared.TICKS_PER_SECOND
WALK_LONGEST :: 6 * shared.TICKS_PER_SECOND
WALK_RANGE :: 12
RUN_SHARE :: 3
ORDER_TRIES :: 20
SPOT_SHARE :: 10
CONNECT_LIMIT :: 10 * time.Second

@(rodata)
WORDS := [?]string {
  "Hello!",
  "Is it going to rain?",
  "Who took the good barrel?",
  "Meet me at the pump.",
  "I walk to the wreck now. Come with me, but bring a lantern and some dry matches.",
}

Options :: struct {
  join:    string `usage:"The multiplayer server. The default is localhost:8020."`,
  name:    string `usage:"The name of this bot."`,
  seconds: int `usage:"Leave after this time. 0 stays until the process ends."`,
  stay:    int `usage:"Leave and join again each time after this number of seconds. 0 stays."`,
  talk:    int `usage:"Say something each time after this number of seconds. 0 is silent."`,
}

Report :: struct {
  snapshots: int,
  bytes:     int,
  orders:    int,
  joins:     int,
  moves:     int,
  says:      int,
  heard:     int,
  longest:   time.Duration,
}

Visitor :: struct {
  options:  Options,
  link:     websocket.Connection,
  rules:    game.State,
  order_at: u64,
  say_at:   u64,
  hears:    int,
  hex:      game.Hex,
  heard:    time.Tick,
  report:   Report,
}

main :: proc() {
  context.logger = log.create_console_logger(.Warning)
  defer log.destroy_console_logger(context.logger)
  visitor, memory_error := new(Visitor)
  if memory_error != nil {
    log.error("There is no memory for the bot")
    os.exit(1)
  }
  visitor.options = {
    join = shared.SERVER_DEFAULT,
    name = "Bot",
  }
  flags.parse_or_exit(&visitor.options, os.args)
  start := time.tick_now()
  length := time.Duration(visitor.options.seconds) * time.Second
  for {
    left := length - time.tick_since(start)
    if visitor.options.seconds > 0 && left <= 0 {
      break
    }
    if visitor.options.stay > 0 {
      stay := time.Duration(visitor.options.stay) * time.Second
      left = min(left, stay) if visitor.options.seconds > 0 else stay
    }
    if !visit(visitor, left) {
      os.exit(1)
    }
    if visitor.options.stay == 0 {
      break
    }
  }
  report := &visitor.report
  fmt.printfln(
    "snapshots %d bytes %d orders %d moves %d joins %d says %d heard %d longest %.1f",
    report.snapshots,
    report.bytes,
    report.orders,
    report.moves,
    report.joins,
    report.says,
    report.heard,
    time.duration_milliseconds(report.longest),
  )
}

visit :: proc(visitor: ^Visitor, length: time.Duration) -> bool {
  address, ok := websocket.address_parse(visitor.options.join)
  if !ok {
    log.error("The address of the server is wrong")
    return false
  }
  socket, fault := websocket.dial(address)
  if fault != "" {
    log.errorf("Cannot reach the server: %s", fault)
    return false
  }
  if !websocket.greet(&visitor.link, socket, address.host) {
    log.error("Cannot greet the server")
    return false
  }
  defer websocket.close(&visitor.link)
  rules := &visitor.rules
  game.state_init(rules, 1)
  game.online_join(rules, visitor.options.name, u32(rand.int_max(len(game.Character))))
  visitor.order_at = 0
  visitor.say_at = 0
  visitor.hears = 0
  visitor.heard = {}
  start := time.tick_now()
  next := start
  for length <= 0 || time.tick_since(start) < length {
    if !visitor_step(visitor) {
      return false
    }
    if rules.online.status.state != .Playing && time.tick_since(start) > CONNECT_LIMIT {
      log.error("The server does not let the bot in")
      return false
    }
    mem.free_all(context.temp_allocator)
    next = time.tick_add(next, TICK)
    left := time.tick_diff(time.tick_now(), next)
    if left > 0 {
      time.sleep(left)
    } else {
      next = time.tick_now()
    }
  }
  return true
}

@(private = "file")
visitor_step :: proc(visitor: ^Visitor) -> bool {
  link, rules := &visitor.link, &visitor.rules
  websocket.update(link)
  playing := rules.online.status.state == .Playing
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  for data in websocket.next_message(link, buffer[:]) {
    if !game.online_receive(rules, data) {
      log.error("The server sent a message that the bot cannot read")
      return false
    }
    visitor.report.bytes += len(data)
    if playing {
      now := time.tick_now()
      if visitor.heard != {} {
        visitor.report.longest = max(visitor.report.longest, time.tick_diff(visitor.heard, now))
      }
      visitor.heard = now
      visitor.report.snapshots += 1
    }
  }
  if rules.online.status.state == .Refused {
    log.errorf("The server refused the bot: %v", rules.online.status.refusal)
    return false
  }
  visitor.report.joins += int(!playing && rules.online.status.state == .Playing)
  if link.state == .Closed {
    log.error("The server closed the connection")
    return false
  }
  visitor.report.heard += rules.online.hears - visitor.hears
  visitor.hears = rules.online.hears
  visitor_talk(visitor)
  if link.state == .Open {
    data: [protocol.CLIENT_MESSAGE_LIMIT]u8
    for {
      message := game.online_send(rules, data[:])
      if len(message) == 0 {
        break
      }
      websocket.send_message(link, message)
    }
  }
  game.state_step(rules, {order = visitor_order(visitor)})
  if hex := rules.actors[game.PLAYER].hex; hex != visitor.hex {
    visitor.hex = hex
    visitor.report.moves += 1
  }
  return true
}

@(private = "file")
visitor_talk :: proc(visitor: ^Visitor) {
  rules := &visitor.rules
  if visitor.options.talk <= 0 || !rules.online.shown || rules.tick < visitor.say_at {
    return
  }
  pause := visitor.options.talk * shared.TICKS_PER_SECOND
  if visitor.say_at > 0 && game.online_say(rules, rand.choice(WORDS[:])) {
    visitor.report.says += 1
  }
  visitor.say_at = rules.tick + u64(pause / 2 + rand.int_max(pause) + 1)
}

@(private = "file")
visitor_order :: proc(visitor: ^Visitor) -> shared.Order {
  rules := &visitor.rules
  if !rules.online.shown || rules.tick < visitor.order_at {
    return shared.NO_ORDER
  }
  visitor.order_at = rules.tick + WALK_SHORTEST + u64(rand.int_max(WALK_LONGEST - WALK_SHORTEST))
  if rand.int_max(SPOT_SHARE) == 0 {
    visitor.report.orders += 1
    return game.order_of(game.LEVEL_SPOTS[rand.choice_enum(game.Spot_Kind)].at)
  }
  start := rules.actors[game.PLAYER].hex
  for _ in 0 ..< ORDER_TRIES {
    hex := game.Hex {
      start.column + i16(rand.int_max(2 * WALK_RANGE + 1)) - WALK_RANGE,
      start.row + i16(rand.int_max(2 * WALK_RANGE + 1)) - WALK_RANGE,
    }
    if game.level_is_open(hex) {
      visitor.report.orders += 1
      return game.order_of(hex, runs = rand.int_max(RUN_SHARE) == 0)
    }
  }
  return shared.NO_ORDER
}

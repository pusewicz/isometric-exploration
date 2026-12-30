package crowd

import "core:fmt"
import "core:mem"
import "core:slice"
import "core:time"

import "../../src/game"
import "../../src/module"
import "../../src/protocol"
import "../../src/shared"

WARM_TICKS :: 10 * shared.TICKS_PER_SECOND
TICKS :: 120 * shared.TICKS_PER_SECOND
ORDER_TICKS :: 210
PATHS :: 20000
FRAMES :: 2000

main :: proc() {
  server, client := new(game.State), new(game.State)
  game.server_init(server, 3)
  hello := protocol.Hello {
    version = protocol.VERSION,
  }
  me: game.Actor_Id
  for index in 0 ..< protocol.MAX_PLAYERS {
    clear(&hello.name)
    append(&hello.name, fmt.tprintf("Bot %d", index))
    hello.character = u32(index % len(game.Character))
    reason: protocol.Reason
    me, reason = game.guest_add(server, &hello)
    assert(reason == .None)
  }
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  game.state_init(client, 1)
  game.online_join(client, "Bot", 0)
  deliver(client, protocol.Welcome{protocol.VERSION, u32(me)}, buffer[:])
  deliver(client, game.roster_take(server), buffer[:])
  deliver(client, game.snapshot_full(server), buffer[:])

  random := game.Random{7}
  rules, takes, encodes, shows: [dynamic]time.Duration
  bytes, largest := 0, 0
  for tick in 0 ..< WARM_TICKS + TICKS {
    start := time.tick_now()
    for index := tick % ORDER_TICKS; index < protocol.MAX_PLAYERS; index += ORDER_TICKS {
      id := game.Actor_Id(len(game.Actor_Id) + index)
      game.guest_order(server, id, u32(near_place(server, id, &random)))
    }
    game.state_step(server, {})
    stepped := time.tick_now()
    if !game.is_people_step(server) {
      continue
    }
    message: protocol.Server_Message = game.snapshot_take(server)
    taken := time.tick_now()
    data := protocol.server_encode(&message, buffer[:])
    encoded := time.tick_now()
    assert(game.online_receive(client, data))
    for client.online.count > 0 {
      game.state_step(client, {})
    }
    shown := time.tick_now()
    if tick < WARM_TICKS {
      continue
    }
    append(&rules, time.tick_diff(start, stepped))
    append(&takes, time.tick_diff(stepped, taken))
    append(&encodes, time.tick_diff(taken, encoded))
    append(&shows, time.tick_diff(encoded, shown))
    bytes += len(data)
    largest = max(largest, len(data))
  }
  report("rules with 256 players", rules[:])
  report("snapshot", takes[:])
  report("encode", encodes[:])
  report("client", shows[:])
  fmt.printfln("%-24s %8.1f bytes, largest %d", "message", f64(bytes) / f64(len(rules)), largest)
  paths_report(server, &random)
  frames_report(client)
  fmt.printfln("%-24s %8d bytes, person %d", "state", size_of(game.State), size_of(game.Actor))
  fmt.printfln("%-24s %16x", "hash of the people", people_hash(server))
}

@(private = "file")
people_hash :: proc(server: ^game.State) -> u64 {
  hash := u64(0xcbf29ce484222325)
  for index in 0 ..< game.actor_count(server) {
    actor := game.actor_at(server, game.Actor_Id(index))
    for value in ([?]int{game.hex_index(actor.hex), int(actor.facing), int(actor.activity), int(actor.units), int(actor.stride)}) {
      hash = (hash ~ u64(value)) * 0x100000001b3
    }
  }
  return hash
}

@(private = "file")
near_place :: proc(server: ^game.State, id: game.Actor_Id, random: ^game.Random) -> int {
  start := game.hex_index(game.actor_at(server, id).hex)
  for {
    index :=
      start +
      (game.random_below(random, 25) - 12) * game.COLUMNS +
      game.random_below(random, 25) -
      12
    if index >= 0 && index < game.COLUMNS * game.ROWS && game.level_is_open(game.hex_at(index)) {
      return index
    }
  }
}

@(private = "file")
deliver :: proc(client: ^game.State, message: protocol.Server_Message, buffer: []u8) {
  message := message
  assert(game.online_receive(client, protocol.server_encode(&message, buffer)))
}

@(private = "file")
paths_report :: proc(server: ^game.State, random: ^game.Random) {
  times := make([]time.Duration, PATHS)
  steps := 0
  for &spent in times {
    id := game.Actor_Id(len(game.Actor_Id) + game.random_below(random, protocol.MAX_PLAYERS))
    from := game.actor_at(server, id).hex
    goal := game.hex_at(game.random_below(random, game.COLUMNS * game.ROWS))
    path: game.Path
    start := time.tick_now()
    game.path_find(server, from, goal, id, &path)
    spent = time.tick_since(start)
    steps += len(path)
  }
  report("one path", times)
  fmt.printfln("%-24s %8d", "steps of all paths", steps)
}

@(private = "file")
frames_report :: proc(client: ^game.State) {
  api := module.module_api()
  view, error := mem.alloc(api.view.size, api.view.align)
  assert(error == nil)
  api.view_init(view, client)
  frame := new(shared.Frame)
  settings := shared.settings_default()
  times := make([]time.Duration, FRAMES)
  for &spent in times {
    game.state_step(client, {})
    start := time.tick_now()
    shared.frame_clear(frame, shared.picture_layout(shared.CANVAS_SMALLEST))
    input := shared.View_Input {
      seconds = shared.TICK_SECONDS,
      scenes  = &api.assets.picture.scenes,
    }
    api.view_update(view, client, input, &settings, frame)
    spent = time.tick_since(start)
    free_all(context.temp_allocator)
  }
  report("frame", times)
}

@(private = "file")
report :: proc(name: string, times: []time.Duration) {
  total: time.Duration
  for spent in times {
    total += spent
  }
  slice.sort(times)
  fmt.printfln(
    "%-24s %8.2f us, slowest 1 %% above %8.2f us",
    name,
    time.duration_microseconds(total) / f64(len(times)),
    time.duration_microseconds(times[len(times) * 99 / 100]),
  )
}

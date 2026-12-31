#+build !js
#+build !freestanding
package game

import "core:fmt"
import "core:testing"

import "../protocol"
import "../shared"

@(private = "file")
hello_of :: proc(name: string, character := Character.Diver) -> protocol.Hello {
  made, _ := protocol.name_make(name)
  return {version = protocol.VERSION, name = made, character = u32(character)}
}

@(private = "file")
server_make :: proc() -> ^State {
  state := new(State)
  server_init(state, 3)
  return state
}

@(private = "file")
join :: proc(t: ^testing.T, state: ^State, name: string) -> Actor_Id {
  hello := hello_of(name)
  id, reason := guest_add(state, &hello)
  testing.expect_value(t, reason, protocol.Reason.None)
  return id
}

@(test)
players_get_their_own_places :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  for index in 0 ..< protocol.MAX_PLAYERS {
    join(t, server, fmt.tprintf("Player %d", index))
    testing.expect(t, state_is_valid(server))
  }
  hello := hello_of("One more")
  _, reason := guest_add(server, &hello)
  testing.expect_value(t, reason, protocol.Reason.Full)
  fourth := Actor_Id(len(Actor_Id) + 3)
  guest_remove(server, fourth)
  testing.expect_value(t, join(t, server, "One more"), fourth)
}

@(test)
bad_visitors_are_refused :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  join(t, server, "Ada")
  taken, old, nameless, faceless := hello_of("Ada"), hello_of("Bo"), hello_of(""), hello_of("Bo")
  old.version += 1
  faceless.character = len(Character)
  cases := [?]struct {
    hello:  ^protocol.Hello,
    reason: protocol.Reason,
  }{{&taken, .Name_Taken}, {&old, .Version}, {&nameless, .Name}, {&faceless, .Character}}
  for c in cases {
    _, reason := guest_add(server, c.hello)
    testing.expect_value(t, reason, c.reason)
  }
}

@(test)
a_client_tells_which_side_is_old :: proc(t: ^testing.T) {
  client := new(State)
  defer free(client)
  cases := [?]struct {
    message: protocol.Server_Message,
    refusal: shared.Online_Refusal,
  } {
    {protocol.Refusal{.Version, protocol.VERSION + 1}, .Version},
    {protocol.Refusal{.Version, protocol.VERSION - 1}, .Server_Old},
    {protocol.Refusal{reason = .Version}, .Server_Old},
    {protocol.Refusal{.Full, protocol.VERSION}, .Full},
    {protocol.Welcome{protocol.VERSION + 1, u32(FIRST_GUEST)}, .Version},
    {protocol.Welcome{protocol.VERSION - 1, u32(FIRST_GUEST)}, .Server_Old},
  }
  for &c in cases {
    state_init(client, 9)
    online_join(client, "Bo", u32(Character.Courier))
    buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
    testing.expect(t, online_receive(client, protocol.server_encode(&c.message, buffer[:])))
    testing.expect_value(t, client.online.status, shared.Online_Status{.Refused, c.refusal})
  }
}

@(test)
many_players_walk_and_the_camp_stays_valid :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  random := Random{77}
  starts: [protocol.MAX_PLAYERS]Hex
  moved: [protocol.MAX_PLAYERS]bool
  for index in 0 ..< protocol.MAX_PLAYERS {
    id := join(t, server, fmt.tprintf("Player %d", index))
    starts[index] = guest_at(server, id).hex
  }
  for tick in 0 ..< 40 * 60 {
    index := random_below(&random, COLUMNS * ROWS + 50)
    if index >= COLUMNS * ROWS || level_is_open(hex_at(index)) {
      guest_order(server, Actor_Id(len(Actor_Id) + tick % protocol.MAX_PLAYERS), u32(index))
    }
    state_step(server, {})
    for &guest, slot in server.guests {
      moved[slot] |= guest.hex != starts[slot]
    }
    if !testing.expectf(t, state_is_valid(server), "tick %d", tick) {
      return
    }
  }
  still := 0
  for walked in moved {
    still += int(!walked)
  }
  testing.expectf(t, still < protocol.MAX_PLAYERS / 20, "%d players did not move", still)
  testing.expect(t, server.actors[PLAYER].activity == .Away)
  testing.expect(t, server.actors[.Raider].activity == .Away)
}

@(private = "file")
deliver :: proc(t: ^testing.T, server, client: ^State, message: protocol.Server_Message) {
  message := message
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  testing.expect(t, online_receive(client, protocol.server_encode(&message, buffer[:])))
}

@(test)
a_client_shows_the_people_of_the_server :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  other := join(t, server, "Ada")
  client := new(State)
  defer free(client)
  state_init(client, 9)
  online_join(client, "Bo", u32(Character.Courier))
  buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
  message, ok := protocol.client_decode(online_send(client, buffer[:]))
  testing.expect(t, ok)
  hello := message.(protocol.Hello)
  testing.expect(t, online_send(client, buffer[:]) == nil)
  me, reason := guest_add(server, &hello)
  testing.expect_value(t, reason, protocol.Reason.None)
  deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(me)})
  deliver(t, server, client, roster_take(server))
  deliver(t, server, client, snapshot_full(server))
  goal := guest_at(server, other).hex
  for direction in Direction {
    if level_is_open(hex_next(goal, direction)) &&
       !is_occupied(server, hex_next(goal, direction), other) {
      goal = hex_next(goal, direction)
      break
    }
  }
  guest_order(server, other, u32(hex_index(goal)))
  for _ in 0 ..< 300 {
    state_step(server, {})
    if is_people_step(server) {
      deliver(t, server, client, snapshot_take(server))
    }
    state_step(client, {})
    if client.online.shown {
      testing.expect(t, state_is_valid(client))
    }
  }
  testing.expect_value(t, guest_at(server, other).hex, goal)
  testing.expect_value(t, guest_at(client, other).hex, goal)
  testing.expect_value(t, client.actors[PLAYER].hex, guest_at(server, me).hex)
  testing.expect_value(t, client.actors[PLAYER].character, Character.Courier)
  testing.expect_value(t, guest_at(client, other).character, Character.Diver)
  testing.expect(t, guest_at(client, me).activity == .Away)
  testing.expect_value(t, string(guest_name(client, other)[:]), "Ada")
  guest_remove(server, other)
  deliver(t, server, client, snapshot_take(server))
  for _ in 0 ..< 30 {
    state_step(client, {})
  }
  testing.expect(t, guest_at(client, other).activity == .Away)
}

@(test)
a_client_refuses_numbers_out_of_range :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  me := join(t, server, "Ada")
  client := new(State)
  defer free(client)
  state_init(client, 9)
  online_join(client, "Ada", 0)
  deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(me)})
  changes := [?]proc(snapshot: ^protocol.Snapshot) {
    proc(snapshot: ^protocol.Snapshot) {snapshot.actors[0].id = ACTORS},
    proc(snapshot: ^protocol.Snapshot) {snapshot.actors[0].hex = COLUMNS * ROWS},
    proc(snapshot: ^protocol.Snapshot) {snapshot.actors[0].facing = 6},
    proc(snapshot: ^protocol.Snapshot) {snapshot.actors[0].activity = len(Activity)},
    proc(snapshot: ^protocol.Snapshot) {snapshot.actors[0].units = 127},
    proc(snapshot: ^protocol.Snapshot) {camp := &snapshot.camp.?; camp.station = 99},
    proc(snapshot: ^protocol.Snapshot) {camp := &snapshot.camp.?; clear(&camp.uses)},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.day_start = TIME_LIMIT},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.date_start = TIME_LIMIT},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.weather = len(shared.Weather)},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.next = len(shared.Weather)},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.rain =
        protocol.WHOLE_SHARE + 1},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.strikes = max(u32)},
    proc(snapshot: ^protocol.Snapshot) {sky := &snapshot.sky.?; sky.strike_age = max(u32)},
  }
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  for change in changes {
    snapshot := snapshot_full(server)
    append(&snapshot.actors, protocol.Actor{})
    change(&snapshot)
    message: protocol.Server_Message = snapshot
    testing.expect(t, !online_receive(client, protocol.server_encode(&message, buffer[:])))
  }
  message: protocol.Server_Message = protocol.Welcome{protocol.VERSION, 0}
  testing.expect(t, !online_receive(client, protocol.server_encode(&message, buffer[:])))
}

@(test)
a_late_client_follows_a_full_camp_exactly :: proc(t: ^testing.T) {
  server, client := server_make(), new(State)
  defer free(server)
  defer free(client)
  for index in 0 ..< protocol.MAX_PLAYERS - 1 {
    join(t, server, fmt.tprintf("Player %d", index))
  }
  random := Random{5}
  me: Actor_Id
  ran := false
  for tick in 0 ..< 20 * 60 {
    if tick % 2 == 0 {
      id := Actor_Id(len(Actor_Id) + random_below(&random, protocol.MAX_PLAYERS - 1))
      guest_order(server, id, u32(random_below(&random, COLUMNS * ROWS)), runs = tick % 4 == 0)
    }
    if tick == 300 {
      state_init(client, 9)
      online_join(client, "Late", 0)
      me = join(t, server, "Late")
      deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(me)})
      deliver(t, server, client, roster_take(server))
      deliver(t, server, client, snapshot_full(server))
    }
    if tick == 600 {
      guest_remove(server, FIRST_GUEST)
    }
    if tick == 700 {
      again := join(t, server, "Again")
      testing.expect_value(t, again, FIRST_GUEST)
      deliver(t, server, client, roster_of(server, again))
    }
    state_step(server, {})
    if !is_people_step(server) {
      continue
    }
    snapshot := snapshot_take(server)
    if tick < 300 {
      continue
    }
    deliver(t, server, client, snapshot)
    for client.online.count > 0 {
      state_step(client, {})
    }
    for index in 0 ..< ACTORS {
      id := Actor_Id(index)
      if id == PLAYER {
        continue
      }
      first := actor_at(server, id)
      second := actor_at(client, PLAYER if id == me else id)
      same :=
        first.activity == second.activity &&
        (first.activity == .Away ||
            (!is_guest(id) ||
                id == me ||
                string(guest_name(server, id)[:]) == string(guest_name(client, id)[:])) &&
              (first.hex == second.hex &&
                  first.facing == second.facing &&
                  first.units == second.units &&
                  first.stride == second.stride))
      ran |= second.activity == .Run
      if !testing.expectf(t, same, "tick %d, %v: %v and %v", tick, id, first^, second^) {
        return
      }
    }
  }
  testing.expect(t, ran)
}

@(test)
orders_out_of_range_are_ignored :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  id := join(t, server, "Ada")
  hex := guest_at(server, id).hex
  for order in ([?]u32{COLUMNS * ROWS, COLUMNS * ROWS + 1, 1 << 31, max(u32)}) {
    guest_order(server, id, order)
    for _ in 0 ..< 60 {
      state_step(server, {})
    }
    testing.expect_value(t, guest_at(server, id).hex, hex)
  }
}

@(private = "file")
client_make :: proc(
  t: ^testing.T,
  server: ^State,
  name: string,
  choice: shared.Weather_Choice,
) -> ^State {
  client := new(State)
  state_init(client, 9)
  weather_choose(client, choice)
  online_join(client, name, 0)
  deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(join(t, server, name))})
  deliver(t, server, client, snapshot_full(server))
  return client
}

@(test)
all_clients_have_the_sky_of_the_server :: proc(t: ^testing.T) {
  STALL_TICKS :: 20 * shared.TICKS_PER_SECOND
  server := server_make()
  date_follow(server, 900_000_000)
  defer free(server)
  ada := client_make(t, server, "Ada", .Storm)
  defer free(ada)
  bo: ^State
  defer free(bo)
  kinds: bit_set[shared.Weather]
  moods: bit_set[shared.Mood]
  strikes := 0
  for tick in 0 ..< 30 * 60 * shared.TICKS_PER_SECOND {
    if tick == 5 * HOUR_TICKS {
      moment_set(server, DAY_TICKS + HOUR_TICKS)
    }
    if tick == 10 * 60 * shared.TICKS_PER_SECOND + 1 {
      bo = client_make(t, server, "Bo", .Clear)
    }
    state_step(server, {})
    if is_people_step(server) {
      snapshot := snapshot_take(server)
      deliver(t, server, ada, snapshot)
      if bo != nil {
        deliver(t, server, bo, snapshot)
      }
    }
    kinds += {server.sky.kind}
    moods += {time_mood(server)}
    strikes = max(strikes, server.sky.strikes)
    state_step(ada, {pressed = {.Time}})
    late := tick % (5 * STALL_TICKS)
    if bo == nil || late < STALL_TICKS {
      continue
    }
    state_step(bo, {})
    if late < STALL_TICKS + shared.TICKS_PER_SECOND {
      continue
    }
    for client in ([?]^State{ada, bo}) {
      gap := abs(int(server.tick) - int(client.tick))
      if !testing.expectf(t, gap <= shared.TICKS_PER_SECOND / 2, "tick %d, gap %d", tick, gap) {
        return
      }
      if client.online.tick != server.tick || client.online.count > 0 {
        continue
      }
      same :=
        client.day_start == server.day_start &&
        day_now(client) == day_now(server) &&
        client.sky.kind == server.sky.kind &&
        client.sky.strikes == server.sky.strikes &&
        weather_forecast(client) == weather_forecast(server) &&
        abs(client.sky.clouds - server.sky.clouds) < 0.003 &&
        abs(client.sky.rain - server.sky.rain) < 0.003 &&
        abs(client.sky.wind - server.sky.wind) < 0.003 &&
        abs(client.sky.wetness - server.sky.wetness) < 0.003 &&
        abs(client.sky.strike.side - server.sky.strike.side) < 0.001 &&
        abs(client.sky.strike.away - server.sky.strike.away) < 0.001
      if !testing.expectf(t, same, "tick %d: %v and %v", tick, client.sky, server.sky) {
        return
      }
      testing.expect(t, state_is_valid(client))
    }
  }
  testing.expect_value(t, kinds, ~bit_set[shared.Weather]{})
  testing.expect_value(t, moods, ~bit_set[shared.Mood]{})
  testing.expect(t, strikes > 0)
}

@(test)
a_client_cannot_change_the_shared_sky :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  client := client_make(t, server, "Ada", .Automatic)
  defer free(client)
  state_step(client, {})
  revision, start, choice := client.save_revision, client.day_start, client.sky.choice
  client.panel = true
  client.row = .Weather
  state_step(client, {pressed = {.Right}})
  state_step(client, {pressed = {.Time}})
  state_step(client, {order = order_of_time(3 * HOUR_MINUTES)})
  testing.expect_value(t, client.save_revision, revision)
  testing.expect_value(t, client.day_start, start)
  testing.expect_value(t, client.sky.choice, choice)
}

@(test)
time_never_goes_back_on_a_client :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  state_step(server, {})
  client := client_make(t, server, "Ada", .Automatic)
  defer free(client)
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  message: protocol.Server_Message = protocol.Snapshot{}
  testing.expect(t, !online_receive(client, protocol.server_encode(&message, buffer[:])))
}

@(test)
messages_keep_their_age_when_the_clock_changes :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  server.tick = 1_000_000
  other := join(t, server, "Bo")
  client := client_make(t, server, "Ada", .Automatic)
  defer free(client)
  deliver(t, server, client, roster_take(server))
  words, _ := protocol.words_make("Hello")
  deliver(t, server, client, protocol.Speech{u32(other), words})
  for online_say(client, "Hello") {
    client.online.said = nil
  }
  heard := client.tick - client.online.heard[0].tick
  wait := client.online.say_at - client.tick
  state_step(client, {})
  testing.expect_value(t, client.tick, server.tick)
  testing.expect_value(t, client.tick - client.online.heard[0].tick, heard + 1)
  testing.expect_value(t, client.online.say_at - client.tick, wait - 1)
}

@(test)
a_client_waits_after_many_messages :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  me := join(t, server, "Ada")
  client := new(State)
  defer free(client)
  state_init(client, 9)
  testing.expect(t, !online_say(client, "Hello"))
  online_join(client, "Ada", 0)
  testing.expect(t, !online_say(client, "Hello"))
  deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(me)})
  testing.expect(t, !online_say(client, "   "))
  buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
  online_send(client, buffer[:])
  server_say_at: u64
  say :: proc(t: ^testing.T, server, client: ^State, say_at: ^u64) -> bool {
    can := online_can_say(client)
    said := online_say(client, "Hello")
    testing.expect_value(t, said, can)
    if !said {
      return false
    }
    buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
    message, ok := protocol.client_decode(online_send(client, buffer[:]))
    testing.expect(t, ok)
    words := message.(protocol.Say).words
    testing.expect(t, guest_say(server, &words, say_at))
    return true
  }
  count := 0
  for say(t, server, client, &server_say_at) {
    count += 1
  }
  testing.expect(t, count > 1 && count < 10)
  waited := 0
  for !online_can_say(client) && waited < 600 {
    state_step(client, {})
    state_step(server, {})
    waited += 1
  }
  testing.expect(t, waited > 0 && waited < 600)
  testing.expect(t, say(t, server, client, &server_say_at))
}

@(test)
a_client_hears_only_valid_words_of_players :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  me := join(t, server, "Ada")
  other := join(t, server, "Bo")
  client := new(State)
  defer free(client)
  state_init(client, 9)
  online_join(client, "Ada", 0)
  words, _ := protocol.words_make("Hello")
  early: protocol.Server_Message = protocol.Speech{u32(other), words}
  buffer: [protocol.SERVER_MESSAGE_LIMIT]u8
  testing.expect(t, online_receive(client, protocol.server_encode(&early, buffer[:])))
  testing.expect_value(t, client.online.hears, 0)
  deliver(t, server, client, protocol.Welcome{protocol.VERSION, u32(me)})
  deliver(t, server, client, roster_take(server))
  for _ in 0 ..< SPEECH_LIMIT + 3 {
    deliver(t, server, client, protocol.Speech{u32(other), words})
  }
  testing.expect_value(t, client.online.hears, SPEECH_LIMIT + 3)
  testing.expect_value(t, string(client.online.heard[2].name[:]), "Bo")
  bad: protocol.Words
  append(&bad, "\x01")
  for speech in ([?]protocol.Speech{{ACTORS, words}, {0, words}, {u32(other), {}}, {u32(other), bad}}) {
    message: protocol.Server_Message = speech
    testing.expect(t, !online_receive(client, protocol.server_encode(&message, buffer[:])))
  }
}

@(test)
a_client_sends_a_run_and_the_server_runs :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  ada := client_make(t, server, "Ada", .Clear)
  defer free(ada)
  for ada.online.count > 0 {
    state_step(ada, {})
  }
  id := ada.online.me
  buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
  for len(online_send(ada, buffer[:])) > 0 {
  }
  for runs in ([?]bool{true, false}) {
    state_step(ada, {order = order_of(LEVEL_SPOTS[.Pump].at, runs)})
    message, ok := protocol.client_decode(online_send(ada, buffer[:]))
    testing.expect(t, ok)
    walk, is_walk := message.(protocol.Walk)
    testing.expect(t, is_walk && walk.runs == runs)
    guest_order(server, id, walk.hex, walk.runs)
    testing.expect_value(t, guest_at(server, id).activity, Activity.Run if runs else .Walk)
  }
}

@(test)
all_players_see_the_same_alarm :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  ada := client_make(t, server, "Ada", .Clear)
  defer free(ada)
  bo: ^State
  defer free(bo)
  compared: [2]int
  for tick in 0 ..< 20 * shared.TICKS_PER_SECOND {
    if tick == 3 * shared.TICKS_PER_SECOND {
      spot_use(server, .Door)
    }
    if tick == 8 * shared.TICKS_PER_SECOND {
      bo = client_make(t, server, "Bo", .Clear)
    }
    state_step(server, {})
    if is_people_step(server) {
      snapshot := snapshot_take(server)
      deliver(t, server, ada, snapshot)
      if bo != nil {
        deliver(t, server, bo, snapshot)
      }
    }
    for client, index in ([?]^State{ada, bo}) {
      if client == nil {
        continue
      }
      state_step(client, {})
      _, on := alarm_age(server)
      if _, shown := alarm_age(client); on && shown {
        gap := abs(int(client.alarm_until) - int(server.alarm_until))
        testing.expectf(t, gap <= shared.TICKS_PER_SECOND / 4, "tick %d, gap %d", tick, gap)
        compared[index] += 1
      }
    }
  }
  testing.expectf(t, compared[0] > 700 && compared[1] > 400, "%v", compared)
  _, on := alarm_age(ada)
  testing.expect(t, !on)
}

@(test)
a_client_talks_and_the_server_holds_the_stranger :: proc(t: ^testing.T) {
  server := server_make()
  defer free(server)
  ada := client_make(t, server, "Ada", .Clear)
  defer free(ada)
  id := ada.online.me
  buffer: [protocol.CLIENT_MESSAGE_LIMIT]u8
  exchange :: proc(t: ^testing.T, server, client: ^State, buffer: []u8, order: shared.Order) {
    state_step(client, {order = order})
    for {
      data := online_send(client, buffer)
      if len(data) == 0 {
        break
      }
      message, ok := protocol.client_decode(data)
      testing.expect(t, ok)
      if walk, is_walk := message.(protocol.Walk); is_walk {
        guest_order(server, client.online.me, walk.hex, walk.runs)
      }
    }
    state_step(server, {})
    if is_people_step(server) {
      deliver(t, server, client, snapshot_take(server))
    }
  }
  for _ in 0 ..< 60 {
    exchange(t, server, ada, buffer[:], shared.NO_ORDER)
  }
  exchange(t, server, ada, buffer[:], order_of(ada.actors[.Beggar].hex))
  for _ in 0 ..< 20 * 60 {
    exchange(t, server, ada, buffer[:], shared.NO_ORDER)
    if ada.dialog.open {
      break
    }
  }
  if !testing.expect(t, ada.dialog.open) {
    return
  }
  for _ in 0 ..< 60 * 60 {
    exchange(t, server, ada, buffer[:], shared.NO_ORDER)
  }
  testing.expect(t, ada.dialog.open)
  testing.expect_value(t, server.actors[.Beggar].activity, Activity.Talk)
  testing.expect_value(t, ada.actors[.Beggar].activity, Activity.Talk)
  last := len(dialog_replies(ada)) - 1
  exchange(t, server, ada, buffer[:], order_of_reply(last))
  exchange(t, server, ada, buffer[:], shared.NO_ORDER)
  testing.expect(t, !ada.dialog.open)
  testing.expect(t, guest_at(server, id).talks == nil)
  for _ in 0 ..< 60 {
    exchange(t, server, ada, buffer[:], shared.NO_ORDER)
  }
  testing.expect(t, !ada.dialog.open)
}

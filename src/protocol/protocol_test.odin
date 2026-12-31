#+build !js
#+build !freestanding
package protocol

import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
name_of :: proc(text: string) -> Name {
  name, _ := name_make(text)
  return name
}

@(private = "file")
words_of :: proc(text: string) -> Words {
  words, _ := words_make(text)
  return words
}

@(private = "file")
expect_client :: proc(t: ^testing.T, message: Client_Message, sample: []u8) {
  buffer: [CLIENT_MESSAGE_LIMIT]u8
  testing.expect(t, slice.equal(client_encode(message, buffer[:]), sample))
  decoded, ok := client_decode(sample)
  testing.expect(t, ok)
  again: [CLIENT_MESSAGE_LIMIT]u8
  testing.expect(t, slice.equal(client_encode(decoded, again[:]), sample))
}

@(private = "file")
expect_server :: proc(t: ^testing.T, message: Server_Message, sample: []u8) {
  message := message
  buffer: [SERVER_MESSAGE_LIMIT]u8
  testing.expect(t, slice.equal(server_encode(&message, buffer[:]), sample))
  decoded: Server_Message
  testing.expect(t, server_decode(sample, &decoded))
  again: [SERVER_MESSAGE_LIMIT]u8
  testing.expect(t, slice.equal(server_encode(&decoded, again[:]), sample))
}

@(test)
messages_have_the_bytes_of_protoc :: proc(t: ^testing.T) {
  expect_client(t, Hello{1, name_of("Łucja"), 3}, #load("samples/hello.bin"))
  expect_client(t, Walk{1234, true}, #load("samples/walk.bin"))
  expect_client(t, Say{words_of("Grüße! Is it raining?")}, #load("samples/say.bin"))
  expect_server(t, Welcome{1, 7}, #load("samples/welcome.bin"))
  expect_server(t, Refusal{.Name_Taken, 1}, #load("samples/refusal.bin"))
  expect_server(t, Speech{6, words_of("Żółw & \"cat\"")}, #load("samples/speech.bin"))
  roster: Roster
  append(&roster.players, Player{5, name_of("Ada"), 0}, Player{6, name_of("Bo"), 1})
  expect_server(t, roster, #load("samples/roster.bin"))
  camp := Camp {
    lamp_on     = true,
    station     = 2,
    flare_ticks = 90,
    pets        = 4,
    alarm_ticks = 600,
  }
  append(&camp.uses, 0, 1, 300)
  snapshot := Snapshot {
    tick = 5_000_000_000,
    camp = camp,
    sky  = Sky{1_000_000, 3, 2, 10_000, 9_500, 10_000, 4_000, 7, 5, 2_500, 10_000, 900_000_000},
  }
  append(&snapshot.actors, Actor{5, 1500, 3, 1, 9, 6, 1502}, Actor{id = 1, hex = 200})
  append(&snapshot.turns, Turn{258, 4})
  expect_server(t, snapshot, #load("samples/snapshot.bin"))
}

@(test)
the_largest_message_fits :: proc(t: ^testing.T) {
  most := max(u32)
  camp := Camp {
    lamp_on     = true,
    station     = most,
    flare_ticks = most,
    pets        = most,
    alarm_ticks = most,
  }
  for _ in 0 ..< MAX_USES {
    append(&camp.uses, most)
  }
  snapshot := Snapshot {
    tick = max(u64),
    camp = camp,
    sky  = Sky{most, most, most, most, most, most, most, most, most, most, most, most},
  }
  for _ in 0 ..< MAX_ACTORS {
    append(&snapshot.actors, Actor{511, 4095, 7, 15, 127, 31, 4095})
    append(&snapshot.turns, Turn{511, 7})
  }
  roster: Roster
  for _ in 0 ..< MAX_PLAYERS {
    append(&roster.players, Player{most, name_of("ÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄÄ"), most})
  }
  buffer: [SERVER_MESSAGE_LIMIT]u8
  for message in ([?]Server_Message{snapshot, roster}) {
    message := message
    testing.expect(t, server_encode(&message, buffer[:]) != nil)
  }
  longest := strings.repeat("Ä", WORDS_LETTERS, context.temp_allocator)
  small: [CLIENT_MESSAGE_LIMIT]u8
  testing.expect(t, client_encode(Say{words_of(longest)}, small[:]) != nil)
}

@(test)
damaged_messages_are_refused :: proc(t: ^testing.T) {
  message: Server_Message
  sample := #load("samples/snapshot.bin", []u8)
  for size in 0 ..< len(sample) {
    testing.expectf(t, !server_decode(sample[:size], &message), "%d bytes", size)
  }
  copied: [SERVER_MESSAGE_LIMIT]u8
  data := copied[:copy(copied[:], sample)]
  for index in 0 ..< len(data) {
    for bit in u8(0) ..< 8 {
      data[index] ~= 1 << bit
      server_decode(data, &message)
      client_decode(data)
      data[index] ~= 1 << bit
    }
  }
  for bad in ([?]string{"", "\x0b", "\x00\x00", "\x0a\xff\xff\xff\xff\xff\xff\xff\xff\xff\x01"}) {
    _, ok := client_decode(transmute([]u8)bad)
    testing.expect(t, !ok)
  }
}

@(test)
fields_of_a_newer_version_are_skipped :: proc(t: ^testing.T) {
  data := [?]u8{0x12, 0x07, 0x08, 0x05, 0x50, 0x01, 0x5a, 0x01, 0x07}
  message, ok := client_decode(data[:])
  testing.expect(t, ok)
  walk, is_walk := message.(Walk)
  testing.expect(t, is_walk && walk.hex == 5)
}

@(test)
names_have_letters_that_the_font_can_draw :: proc(t: ^testing.T) {
  for name in ([?]string{"Ada", "Żółć 7", "O'Neil", "a", "abcdefghijklmnop"}) {
    testing.expectf(t, name_is_valid(name), "%q", name)
  }
  for name in ([?]string{"", " Ada", "Ada ", "abcdefghijklmnopq", "a\nb", "<b>", "\xff", "日本"}) {
    testing.expectf(t, !name_is_valid(name), "%q", name)
  }
}

@(test)
words_keep_only_letters_that_the_font_can_draw :: proc(t: ^testing.T) {
  cases := [?][2]string {
    {"Hello", "Hello"},
    {"  Hello \n", "Hello"},
    {"Żółć & Größe <b> 100%", "Żółć & Größe <b> 100%"},
    {"It’s “fine”… yes—no", "It's \"fine\". yes-no"},
    {"a\nb\tc\x00d", "a b c?d"},
    {"日本 🐈", "?? ?"},
  }
  for c in cases {
    words, ok := words_make(c[0])
    testing.expectf(t, ok, "%q", c[0])
    testing.expect_value(t, string(words[:]), c[1])
  }
  for empty in ([?]string{"", "   ", "\n\t"}) {
    _, ok := words_make(empty)
    testing.expectf(t, !ok, "%q", empty)
  }
  long := strings.repeat("ab ", WORDS_LETTERS, context.temp_allocator)
  words, ok := words_make(long)
  testing.expect(t, ok)
  testing.expect(t, strings.has_prefix(long, string(words[:])))
  testing.expect(t, len(words) >= WORDS_LETTERS - 1)
  too_long := strings.repeat("a", WORDS_LETTERS + 1, context.temp_allocator)
  for bad in ([?]string{"", " a", "a ", "a\nb", "\xff", "日本", "’", too_long}) {
    testing.expectf(t, !words_are_valid(bad), "%q", bad)
  }
}

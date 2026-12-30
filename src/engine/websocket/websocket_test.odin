#+build !js
package websocket

import "core:net"
import "core:slice"
import "core:testing"
import "core:time"

@(test)
the_accept_code_is_the_one_of_the_standard :: proc(t: ^testing.T) {
  code := accept_code("dGhlIHNhbXBsZSBub25jZQ==")
  testing.expect_value(t, string(code[:]), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
  free_all(context.temp_allocator)
}

@(test)
a_frame_comes_back_with_each_length_and_mask :: proc(t: ^testing.T) {
  payload := make([]u8, 70000)
  defer delete(payload)
  for &value, index in payload {
    value = u8(index * 7)
  }
  data := make([]u8, len(payload) + LONGEST_HEADER)
  defer delete(data)
  for length in ([?]int{0, 1, 125, 126, 65535, 65536, 70000}) {
    for mask in ([?]Maybe([4]u8){nil, [4]u8{1, 2, 3, 250}}) {
      size, ok := frame_write(data, .Binary, payload[:length], mask)
      testing.expect(t, ok)
      if length <= 126 {
        for part in 0 ..< size {
          _, _, result := frame_read(data[:part], len(payload))
          testing.expect_value(t, result, Frame_Result.Partial)
        }
      }
      frame, read, result := frame_read(data[:size], len(payload))
      testing.expect_value(t, result, Frame_Result.Ready)
      testing.expect_value(t, read, size)
      testing.expect(t, frame.final && frame.masked == (mask != nil))
      testing.expect(t, slice.equal(frame.payload, payload[:length]))
    }
  }
}

@(test)
bad_frames_are_refused :: proc(t: ^testing.T) {
  cases := [?][4]u8 {
    {0xc2, 0, 0, 0},
    {0x83, 0, 0, 0},
    {0x09, 0, 0, 0},
    {0x89, 126, 0, 126},
    {0x82, 126, 0xff, 0xff},
  }
  for &bytes in cases {
    _, _, result := frame_read(bytes[:], 1000)
    testing.expectf(t, result == .Broken, "%v", bytes)
  }
}

@(private = "file")
Pair :: struct {
  server, client: Connection,
}

@(private = "file")
pair_open :: proc(t: ^testing.T) -> ^Pair {
  listener, error := net.listen_tcp({net.IP4_Loopback, 0})
  testing.expect(t, error == nil)
  defer net.close(listener)
  endpoint, _ := net.bound_endpoint(listener)
  pair := new(Pair)
  outer, dial_error := net.dial_tcp(endpoint)
  testing.expect(t, dial_error == nil)
  inner, _, accept_error := net.accept_tcp(listener)
  testing.expect(t, accept_error == nil)
  testing.expect(t, accept(&pair.server, inner))
  testing.expect(t, greet(&pair.client, outer, "localhost"))
  for _ in 0 ..< 1000 {
    if pair.server.state == .Open && pair.client.state == .Open {
      break
    }
    update(&pair.server)
    update(&pair.client)
    time.sleep(time.Millisecond)
  }
  testing.expect_value(t, pair.server.state, State.Open)
  testing.expect_value(t, pair.client.state, State.Open)
  return pair
}

@(private = "file")
wait_message :: proc(c: ^Connection, buffer: []u8) -> []u8 {
  for _ in 0 ..< 1000 {
    update(c)
    if message, ok := next_message(c, buffer); ok {
      return message
    }
    time.sleep(time.Millisecond)
  }
  return nil
}

@(test)
two_ends_greet_and_talk :: proc(t: ^testing.T) {
  pair := pair_open(t)
  defer free(pair)
  buffer: [MESSAGE_LIMIT]u8
  first, second, last := [?]u8{1, 2, 3}, [?]u8{4}, [?]u8{9}
  send_message(&pair.client, first[:])
  send_message(&pair.client, second[:])
  testing.expect(t, slice.equal(wait_message(&pair.server, buffer[:]), first[:]))
  testing.expect(t, slice.equal(wait_message(&pair.server, buffer[:]), second[:]))
  send_message(&pair.server, last[:])
  close(&pair.server)
  testing.expect(t, slice.equal(wait_message(&pair.client, buffer[:]), last[:]))
  testing.expect(t, wait_message(&pair.client, buffer[:]) == nil)
  testing.expect_value(t, pair.client.state, State.Closed)
  free_all(context.temp_allocator)
}

@(test)
a_message_in_parts_is_joined :: proc(t: ^testing.T) {
  pair := pair_open(t)
  defer free(pair)
  key := [4]u8{5, 6, 7, 8}
  parts := [?]struct {
    opcode: Opcode,
    text:   string,
    final:  bool,
  }{{.Binary, "one ", false}, {.Ping, "?", true}, {.Continuation, "two", true}}
  for part in parts {
    data: [64]u8
    size, _ := frame_write(data[:], part.opcode, transmute([]u8)part.text, key)
    if !part.final {
      data[0] &= 0x7f
    }
    net.send_tcp(pair.client.socket, data[:size])
  }
  buffer: [MESSAGE_LIMIT]u8
  testing.expect_value(t, string(wait_message(&pair.server, buffer[:])), "one two")
  close(&pair.server)
  close(&pair.client)
  free_all(context.temp_allocator)
}

@(test)
frames_without_a_mask_close_the_server_end :: proc(t: ^testing.T) {
  pair := pair_open(t)
  defer free(pair)
  data: [64]u8
  payload := [?]u8{1}
  size, _ := frame_write(data[:], .Binary, payload[:])
  net.send_tcp(pair.client.socket, data[:size])
  buffer: [MESSAGE_LIMIT]u8
  testing.expect(t, wait_message(&pair.server, buffer[:]) == nil)
  testing.expect_value(t, pair.server.state, State.Closed)
  close(&pair.client)
  free_all(context.temp_allocator)
}

@(test)
addresses_have_the_forms_that_people_paste :: proc(t: ^testing.T) {
  Case :: struct {
    text, target, host: string,
    secure:             bool,
  }
  cases := [?]Case {
    {"localhost:8020", "localhost:8020", "localhost:8020", false},
    {" ws://10.0.0.2:8020/ ", "10.0.0.2:8020", "10.0.0.2:8020", false},
    {"http://camp.example", "camp.example:80", "camp.example", false},
    {"https://camp.example", "camp.example:443", "camp.example", true},
    {"HTTPS://camp.example/?server=camp.example", "camp.example:443", "camp.example", true},
    {"wss://camp.example:9000/play", "camp.example:9000", "camp.example:9000", true},
    {"camp.example", "camp.example:443", "camp.example", true},
    {"camp.example:80", "camp.example:80", "camp.example:80", false},
  }
  for expected in cases {
    address, ok := address_parse(expected.text)
    testing.expect(t, ok, expected.text)
    testing.expect_value(t, address.target, expected.target)
    testing.expect_value(t, address.host, expected.host)
    testing.expect_value(t, address.secure, expected.secure)
  }
  for wrong in ([?]string{"", "https://", "ftp://camp.example", ":8020"}) {
    _, ok := address_parse(wrong)
    testing.expect(t, !ok, wrong)
  }
  free_all(context.temp_allocator)
}

#+build !js
package websocket

import "core:crypto"
import "core:encoding/base64"
import "core:fmt"
import "core:net"
import "core:strings"
import "core:time"

INBOX_LIMIT :: 32 * 1024
OUTBOX_LIMIT :: 64 * 1024
MESSAGE_LIMIT :: 16 * 1024
PING_INTERVAL :: 5 * time.Second
SILENCE_LIMIT :: 20 * time.Second
@(private = "file")
HEADER_END :: "\r\n\r\n"

Side :: enum u8 {
  Server,
  Client,
}

State :: enum u8 {
  Closed,
  Greeting,
  Open,
}

Connection :: struct {
  socket:   net.TCP_Socket,
  side:     Side,
  state:    State,
  key:      [dynamic; ACCEPT_LETTERS]u8,
  inbox:    [dynamic; INBOX_LIMIT]u8,
  outbox:   [dynamic; OUTBOX_LIMIT]u8,
  parts:    [dynamic; MESSAGE_LIMIT]u8,
  joined:   bool,
  finished: bool,
  ended:    bool,
  heard:    time.Tick,
  pinged:   time.Tick,
  sent:     int,
}

accept :: proc(c: ^Connection, socket: net.TCP_Socket) -> bool {
  begin(c, socket, .Server) or_return
  return true
}

greet :: proc(c: ^Connection, socket: net.TCP_Socket, host: string) -> bool {
  begin(c, socket, .Client) or_return
  bytes: [KEY_BYTES]u8
  crypto.rand_bytes(bytes[:])
  key, _ := base64.encode(bytes[:], allocator = context.temp_allocator)
  append(&c.key, key)
  request := fmt.tprintf(
    "GET / HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n",
    host,
    key,
  )
  append(&c.outbox, request)
  flush(c)
  return c.state != .Closed
}

@(private = "file")
begin :: proc(c: ^Connection, socket: net.TCP_Socket, side: Side) -> bool {
  clear(&c.key)
  clear(&c.inbox)
  clear(&c.outbox)
  clear(&c.parts)
  c.socket = socket
  c.side = side
  c.state = .Greeting
  c.joined = false
  c.finished = false
  c.ended = false
  c.sent = 0
  c.heard = time.tick_now()
  c.pinged = c.heard
  if net.set_blocking(socket, false) != nil || net.set_option(socket, .TCP_Nodelay, true) != nil {
    close(c)
    return false
  }
  return true
}

close :: proc(c: ^Connection) {
  if c.state == .Closed {
    return
  }
  if c.state == .Open {
    send(c, .Close, {})
  }
  if c.state != .Closed {
    drop(c)
  }
}

update :: proc(c: ^Connection, readable := true) {
  if c.state == .Closed {
    return
  }
  if readable {
    receive(c)
  }
  if c.state == .Greeting {
    greeting_read(c)
  }
  if c.state == .Greeting && c.ended {
    drop(c)
  }
  if c.state == .Open && time.tick_since(c.pinged) > PING_INTERVAL {
    c.pinged = time.tick_now()
    send(c, .Ping, {})
  }
  if c.state != .Closed && time.tick_since(c.heard) > SILENCE_LIMIT {
    close(c)
  }
  flush(c)
}

send_message :: proc(c: ^Connection, payload: []u8) {
  if c.state == .Open {
    send(c, .Binary, payload)
  }
}

next_message :: proc(c: ^Connection, buffer: []u8) -> (message: []u8, ok: bool) {
  for c.state == .Open {
    frame, size, result := frame_read(c.inbox[:], MESSAGE_LIMIT)
    if result == .Partial {
      if c.ended {
        drop(c)
      }
      return nil, false
    }
    if result == .Broken || frame.masked != (c.side == .Server) {
      close(c)
      return nil, false
    }
    #partial switch frame.opcode {
    case .Ping:
      payload: [CONTROL_LIMIT]u8
      count := copy(payload[:], frame.payload)
      send(c, .Pong, payload[:count])
    case .Close:
      close(c)
    case .Pong:
    case:
      if (frame.opcode == .Continuation) != c.joined ||
         append(&c.parts, ..frame.payload) != len(frame.payload) {
        close(c)
        return nil, false
      }
      c.joined = !frame.final
      c.finished = frame.final
    }
    drop_front(&c.inbox, size)
    if c.finished {
      c.finished = false
      if len(c.parts) > len(buffer) {
        close(c)
        return nil, false
      }
      count := copy(buffer, c.parts[:])
      clear(&c.parts)
      return buffer[:count], true
    }
  }
  return nil, false
}

@(private = "file")
receive :: proc(c: ^Connection) {
  for !c.ended {
    room := cap(c.inbox) - len(c.inbox)
    if room == 0 {
      return
    }
    chunk: [4096]u8 = ---
    count, error := net.recv_tcp(c.socket, chunk[:min(room, len(chunk))])
    if error == .Would_Block || error == .Interrupted {
      return
    }
    if error != nil || count == 0 {
      c.ended = true
      return
    }
    c.heard = time.tick_now()
    append(&c.inbox, ..chunk[:count])
  }
}

@(private = "file")
send :: proc(c: ^Connection, opcode: Opcode, payload: []u8) {
  data: [MESSAGE_LIMIT + LONGEST_HEADER]u8 = ---
  mask: Maybe([4]u8)
  if c.side == .Client {
    key: [4]u8
    crypto.rand_bytes(key[:])
    mask = key
  }
  size, ok := frame_write(data[:], opcode, payload, mask)
  if !ok {
    drop(c)
    return
  }
  push(c, data[:size])
}

send_frame :: proc(c: ^Connection, frame: []u8) {
  if c.state == .Open {
    push(c, frame)
  }
}

@(private = "file")
push :: proc(c: ^Connection, frame: []u8) {
  rest := frame
  if len(c.outbox) == 0 && !c.ended {
    rest = rest[send_some(c, rest):]
  }
  if cap(c.outbox) - len(c.outbox) < len(rest) {
    drop(c)
    return
  }
  append(&c.outbox, ..rest)
}

@(private = "file")
flush :: proc(c: ^Connection) {
  if c.state == .Closed || c.ended || len(c.outbox) == 0 {
    return
  }
  drop_front(&c.outbox, send_some(c, c.outbox[:]))
}

@(private = "file")
send_some :: proc(c: ^Connection, data: []u8) -> int {
  count, error := net.send_tcp(c.socket, data)
  c.sent += count
  if error != nil && error != .Would_Block && error != .Interrupted {
    c.ended = true
  }
  return count
}

@(private = "file")
drop :: proc(c: ^Connection) {
  net.close(c.socket)
  c.state = .Closed
}

@(private = "file")
greeting_read :: proc(c: ^Connection) {
  text := string(c.inbox[:])
  end := strings.index(text, HEADER_END)
  if end < 0 {
    if len(c.inbox) == cap(c.inbox) {
      close(c)
    }
    return
  }
  head := text[:end + 2]
  if c.side == .Server {
    greeting_answer(c, head)
  } else {
    code := accept_code(string(c.key[:]))
    given, _ := header_find(head, "Sec-WebSocket-Accept")
    if strings.has_prefix(head, "HTTP/1.1 101 ") && given == string(code[:]) {
      c.state = .Open
    } else {
      close(c)
    }
  }
  drop_front(&c.inbox, end + len(HEADER_END))
}

@(private = "file")
greeting_answer :: proc(c: ^Connection, head: string) {
  key, _ := header_find(head, "Sec-WebSocket-Key")
  bytes, _ := base64.decode(key, allocator = context.temp_allocator)
  good :=
    strings.has_prefix(head, "GET ") &&
    header_has(head, "Upgrade", "websocket") &&
    header_has(head, "Connection", "Upgrade") &&
    header_has(head, "Sec-WebSocket-Version", "13") &&
    len(bytes) == KEY_BYTES
  if !good {
    append(
      &c.outbox,
      "HTTP/1.1 426 Upgrade Required\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
    )
    flush(c)
    close(c)
    return
  }
  code := accept_code(key)
  append(
    &c.outbox,
    "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ",
  )
  append(&c.outbox, string(code[:]))
  append(&c.outbox, HEADER_END)
  c.state = .Open
  flush(c)
}

@(private = "file")
drop_front :: proc(buffer: ^$T, count: int) {
  if count <= 0 {
    return
  }
  copy(buffer[:], buffer[count:])
  resize(buffer, len(buffer) - count)
}

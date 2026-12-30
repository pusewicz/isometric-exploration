#+build !js
package websocket

import "core:crypto/legacy/sha1"
import "core:encoding/base64"
import "core:encoding/endian"
import "core:strings"

KEY_BYTES :: 16
ACCEPT_LETTERS :: 28
LONGEST_HEADER :: 14
CONTROL_LIMIT :: 125
@(private = "file")
ACCEPT_SALT :: "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

Opcode :: enum u8 {
  Continuation = 0,
  Text         = 1,
  Binary       = 2,
  Close        = 8,
  Ping         = 9,
  Pong         = 10,
}

Frame :: struct {
  opcode:  Opcode,
  final:   bool,
  masked:  bool,
  payload: []u8,
}

Frame_Result :: enum u8 {
  Partial,
  Ready,
  Broken,
}

accept_code :: proc(key: string) -> (code: [ACCEPT_LETTERS]u8) {
  hash: sha1.Context
  sha1.init(&hash)
  sha1.update(&hash, transmute([]u8)key)
  salt := string(ACCEPT_SALT)
  sha1.update(&hash, transmute([]u8)salt)
  digest: [sha1.DIGEST_SIZE]u8
  sha1.final(&hash, digest[:])
  text, _ := base64.encode(digest[:], allocator = context.temp_allocator)
  copy(code[:], text)
  return code
}

frame_write :: proc(
  data: []u8,
  opcode: Opcode,
  payload: []u8,
  mask: Maybe([4]u8) = nil,
) -> (
  size: int,
  ok: bool,
) {
  if len(data) < len(payload) + LONGEST_HEADER {
    return 0, false
  }
  data[0] = 0x80 | u8(opcode)
  size = 2
  switch {
  case len(payload) <= CONTROL_LIMIT:
    data[1] = u8(len(payload))
  case len(payload) <= int(max(u16)):
    data[1] = 126
    endian.unchecked_put_u16be(data[2:], u16(len(payload)))
    size = 4
  case:
    data[1] = 127
    endian.unchecked_put_u64be(data[2:], u64(len(payload)))
    size = 10
  }
  key, masked := mask.?
  if masked {
    data[1] |= 0x80
    copy(data[size:], key[:])
    size += len(key)
  }
  for value, index in payload {
    data[size + index] = value ~ key[index & 3]
  }
  return size + len(payload), true
}

frame_read :: proc(data: []u8, limit: int) -> (frame: Frame, size: int, result: Frame_Result) {
  if len(data) < 2 {
    return {}, 0, .Partial
  }
  frame.final = data[0] & 0x80 != 0
  frame.masked = data[1] & 0x80 != 0
  if data[0] & 0x70 != 0 {
    return {}, 0, .Broken
  }
  switch code := data[0] & 0x0f; code {
  case 0, 1, 2, 8, 9, 10:
    frame.opcode = Opcode(code)
  case:
    return {}, 0, .Broken
  }
  length := u64(data[1] & 0x7f)
  if frame.opcode >= .Close && (!frame.final || length > CONTROL_LIMIT) {
    return {}, 0, .Broken
  }
  size = 2
  if length == 126 {
    size = 4
  } else if length == 127 {
    size = 10
  }
  if len(data) < size {
    return {}, 0, .Partial
  }
  if length == 126 {
    length = u64(endian.unchecked_get_u16be(data[2:]))
  } else if length == 127 {
    length = endian.unchecked_get_u64be(data[2:])
  }
  if length > u64(limit) {
    return {}, 0, .Broken
  }
  key: [4]u8
  if frame.masked {
    if len(data) < size + len(key) {
      return {}, 0, .Partial
    }
    copy(key[:], data[size:])
    size += len(key)
  }
  if len(data) < size + int(length) {
    return {}, 0, .Partial
  }
  frame.payload = data[size:][:int(length)]
  for &value, index in frame.payload {
    value ~= key[index & 3]
  }
  return frame, size + int(length), .Ready
}

header_find :: proc(text, name: string) -> (value: string, ok: bool) {
  rest := text
  _, _ = strings.split_lines_iterator(&rest)
  for line in strings.split_lines_iterator(&rest) {
    head, mark, tail := strings.partition(line, ":")
    if mark != "" && strings.equal_fold(strings.trim_space(head), name) {
      return strings.trim_space(tail), true
    }
  }
  return "", false
}

header_has :: proc(text, name, wanted: string) -> bool {
  value := header_find(text, name) or_return
  for part in strings.split_iterator(&value, ",") {
    if strings.equal_fold(strings.trim_space(part), wanted) {
      return true
    }
  }
  return false
}

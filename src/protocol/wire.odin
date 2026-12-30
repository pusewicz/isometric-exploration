package protocol

@(private = "file")
LONGEST_VARINT :: 10

@(private)
Wire :: enum u8 {
  Varint  = 0,
  Fixed64 = 1,
  Bytes   = 2,
  Fixed32 = 5,
}

@(private)
Writer :: struct {
  data:   []u8,
  size:   int,
  failed: bool,
}

@(private)
Reader :: struct {
  data: []u8,
  at:   int,
}

@(private)
Field :: struct {
  number: u64,
  wire:   Wire,
  value:  u64,
  bytes:  []u8,
}

@(private = "file")
put_byte :: proc(w: ^Writer, value: u8) {
  if w.size >= len(w.data) {
    w.failed = true
    return
  }
  w.data[w.size] = value
  w.size += 1
}

@(private)
put_varint :: proc(w: ^Writer, value: u64) {
  value := value
  for value >= 0x80 {
    put_byte(w, u8(value & 0x7f) | 0x80)
    value >>= 7
  }
  put_byte(w, u8(value))
}

@(private = "file")
put_tag :: proc(w: ^Writer, number: u64, wire: Wire) {
  put_varint(w, number << 3 | u64(wire))
}

@(private)
put_number :: proc(w: ^Writer, number: u64, value: u64) {
  if value == 0 {
    return
  }
  put_tag(w, number, .Varint)
  put_varint(w, value)
}

@(private)
put_text :: proc(w: ^Writer, number: u64, text: string) {
  if text == "" {
    return
  }
  put_tag(w, number, .Bytes)
  put_varint(w, u64(len(text)))
  for index in 0 ..< len(text) {
    put_byte(w, text[index])
  }
}

@(private)
message_begin :: proc(w: ^Writer, number: u64) -> (start: int) {
  put_tag(w, number, .Bytes)
  return w.size
}

@(private)
message_end :: proc(w: ^Writer, start: int) {
  length := w.size - start
  buffer: [LONGEST_VARINT]u8
  prefix := Writer {
    data = buffer[:],
  }
  put_varint(&prefix, u64(length))
  if w.failed || w.size + prefix.size > len(w.data) {
    w.failed = true
    return
  }
  copy(w.data[start + prefix.size:], w.data[start:w.size])
  copy(w.data[start:], buffer[:prefix.size])
  w.size += prefix.size
}

@(private)
writer_result :: proc(w: ^Writer) -> []u8 {
  return nil if w.failed else w.data[:w.size]
}

@(private)
take_varint :: proc(r: ^Reader) -> (value: u64, ok: bool) {
  for index in 0 ..< LONGEST_VARINT {
    if r.at >= len(r.data) {
      return 0, false
    }
    part := r.data[r.at]
    r.at += 1
    if index == LONGEST_VARINT - 1 && part > 1 {
      return 0, false
    }
    value |= u64(part & 0x7f) << u64(7 * index)
    if part < 0x80 {
      return value, true
    }
  }
  return 0, false
}

@(private = "file")
take_bytes :: proc(r: ^Reader, count: u64) -> (bytes: []u8, ok: bool) {
  if count > u64(len(r.data) - r.at) {
    return nil, false
  }
  bytes = r.data[r.at:][:int(count)]
  r.at += int(count)
  return bytes, true
}

@(private)
has_field :: proc(r: ^Reader) -> bool {
  return r.at < len(r.data)
}

@(private)
take_field :: proc(r: ^Reader) -> (field: Field, ok: bool) {
  tag := take_varint(r) or_return
  field.number = tag >> 3
  if field.number == 0 {
    return {}, false
  }
  switch tag & 7 {
  case u64(Wire.Varint):
    field.wire = .Varint
    field.value = take_varint(r) or_return
  case u64(Wire.Fixed64):
    field.wire = .Fixed64
    field.bytes = take_bytes(r, 8) or_return
  case u64(Wire.Bytes):
    field.wire = .Bytes
    length := take_varint(r) or_return
    field.bytes = take_bytes(r, length) or_return
  case u64(Wire.Fixed32):
    field.wire = .Fixed32
    field.bytes = take_bytes(r, 4) or_return
  case:
    return {}, false
  }
  return field, true
}

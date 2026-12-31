package protocol

import "core:strings"
import "core:unicode/utf8"

VERSION :: 11
MAX_PLAYERS :: 256
MAX_ACTORS :: 16 + MAX_PLAYERS
MAX_USES :: 16
NAME_LETTERS :: 16
NAME_BYTES :: NAME_LETTERS * 2
WORDS_LETTERS :: 80
WORDS_BYTES :: WORDS_LETTERS * 2
CLIENT_MESSAGE_LIMIT :: 256
SERVER_MESSAGE_LIMIT :: 16 * 1024
WHOLE_SHARE :: 10_000
NAME_EXTRA :: "äöüÄÖÜßąćęłńóśźżĄĆĘŁŃÓŚŹŻ"
WORDS_EXTRA :: NAME_EXTRA + "ß"

Name :: [dynamic; NAME_BYTES]u8
Words :: [dynamic; WORDS_BYTES]u8

Hello :: struct {
  version:   u32,
  name:      Name,
  character: u32,
}

Walk :: struct {
  hex:  u32,
  runs: bool,
}

Say :: struct {
  words: Words,
}

Client_Message :: union {
  Hello,
  Walk,
  Say,
}

Welcome :: struct {
  version: u32,
  you:     u32,
}

Reason :: enum u32 {
  None,
  Version,
  Name,
  Name_Taken,
  Character,
  Full,
}

Refusal :: struct {
  reason:  Reason,
  version: u32,
}

Player :: struct {
  id:        u32,
  name:      Name,
  character: u32,
}

Roster :: struct {
  players: [dynamic; MAX_PLAYERS]Player,
}

Actor :: struct {
  id:            u32,
  hex:           u32,
  facing:        u32,
  activity:      u32,
  units:         u32,
  stride:        u32,
  goal_plus_one: u32,
}

Turn :: struct {
  id:     u32,
  facing: u32,
}

Camp :: struct {
  uses:        [dynamic; MAX_USES]u32,
  lamp_on:     bool,
  station:     u32,
  flare_ticks: u32,
  pets:        u32,
  alarm_ticks: u32,
}

Sky :: struct {
  day_start:   u32,
  weather:     u32,
  next:        u32,
  clouds:      u32,
  rain:        u32,
  wind:        u32,
  wetness:     u32,
  strikes:     u32,
  strike_age:  u32,
  strike_away: u32,
  strike_side: u32,
  date_start:  u32,
}

Snapshot :: struct {
  tick:   u64,
  actors: [dynamic; MAX_ACTORS]Actor,
  turns:  [dynamic; MAX_ACTORS]Turn,
  camp:   Maybe(Camp),
  sky:    Maybe(Sky),
}

MAX_HEXES :: 1 << 13
MAX_FACINGS :: 1 << 3
MAX_ACTIVITIES :: 1 << 5
MAX_UNITS :: 1 << 7
MAX_STRIDES :: 1 << 5

#assert(MAX_ACTORS <= 1 << 9)

@(private = "file")
Actor_Bits :: bit_field u64 {
  id:            u32 | 9,
  hex:           u32 | 13,
  facing:        u32 | 3,
  activity:      u32 | 5,
  units:         u32 | 7,
  stride:        u32 | 5,
  goal_plus_one: u32 | 13,
}

@(private = "file")
Turn_Bits :: bit_field u32 {
  facing: u32 | 3,
  id:     u32 | 9,
}

Speech :: struct {
  id:    u32,
  words: Words,
}

Server_Message :: union {
  Welcome,
  Refusal,
  Roster,
  Snapshot,
  Speech,
}

name_make :: proc(text: string) -> (name: Name, ok: bool) {
  if !name_is_valid(text) {
    return {}, false
  }
  append(&name, text)
  return name, true
}

name_is_valid :: proc(text: string) -> bool {
  count := utf8.rune_count_in_string(text)
  if count == 0 || count > NAME_LETTERS || len(text) > NAME_BYTES {
    return false
  }
  if text[0] == ' ' || text[len(text) - 1] == ' ' {
    return false
  }
  for letter in text {
    if !letter_is_valid(letter) {
      return false
    }
  }
  return true
}

@(private = "file")
letter_is_valid :: proc(letter: rune) -> bool {
  switch letter {
  case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', ' ', '-', '_', '.', '\'':
    return true
  }
  for extra in NAME_EXTRA {
    if letter == extra {
      return true
    }
  }
  return false
}

words_make :: proc(text: string) -> (words: Words, ok: bool) {
  count := 0
  for letter in strings.trim_space(text) {
    if count == WORDS_LETTERS {
      break
    }
    bytes, size := utf8.encode_rune(words_letter(letter))
    append(&words, ..bytes[:size])
    count += 1
  }
  for len(words) > 0 && words[len(words) - 1] == ' ' {
    pop(&words)
  }
  return words, words_are_valid(string(words[:]))
}

words_are_valid :: proc(text: string) -> bool {
  count := utf8.rune_count_in_string(text)
  if count == 0 || count > WORDS_LETTERS || len(text) > WORDS_BYTES {
    return false
  }
  if text[0] == ' ' || text[len(text) - 1] == ' ' {
    return false
  }
  for letter in text {
    if words_letter(letter) != letter {
      return false
    }
  }
  return true
}

@(private = "file")
words_letter :: proc(letter: rune) -> rune {
  switch letter {
  case ' ' ..= '~':
    return letter
  case '\t', '\n', '\r', '\u00a0':
    return ' '
  case '‘', '’', '‚':
    return '\''
  case '“', '”', '„':
    return '"'
  case '–', '—':
    return '-'
  case '…':
    return '.'
  }
  for extra in WORDS_EXTRA {
    if letter == extra {
      return letter
    }
  }
  return '?'
}

client_encode :: proc(message: Client_Message, data: []u8) -> []u8 {
  w := Writer {
    data = data,
  }
  message := message
  switch &body in message {
  case Hello:
    start := message_begin(&w, 1)
    put_number(&w, 1, u64(body.version))
    put_text(&w, 2, string(body.name[:]))
    put_number(&w, 3, u64(body.character))
    message_end(&w, start)
  case Walk:
    start := message_begin(&w, 2)
    put_number(&w, 1, u64(body.hex))
    put_number(&w, 2, u64(body.runs))
    message_end(&w, start)
  case Say:
    start := message_begin(&w, 3)
    put_text(&w, 1, string(body.words[:]))
    message_end(&w, start)
  }
  return writer_result(&w)
}

client_decode :: proc(data: []u8) -> (message: Client_Message, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    if field.wire != .Bytes {
      continue
    }
    switch field.number {
    case 1:
      message = hello_decode(field.bytes) or_return
    case 2:
      message = walk_decode(field.bytes) or_return
    case 3:
      message = say_decode(field.bytes) or_return
    }
  }
  return message, message != nil
}

@(private = "file")
hello_decode :: proc(data: []u8) -> (hello: Hello, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      hello.version = number(field) or_return
    case 2:
      hello.name = text(field, Name) or_return
    case 3:
      hello.character = number(field) or_return
    }
  }
  return hello, true
}

@(private = "file")
walk_decode :: proc(data: []u8) -> (walk: Walk, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      walk.hex = number(field) or_return
    case 2:
      runs := number(field) or_return
      walk.runs = runs != 0
    }
  }
  return walk, true
}

@(private = "file")
say_decode :: proc(data: []u8) -> (say: Say, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    if field.number == 1 {
      say.words = text(field, Words) or_return
    }
  }
  return say, true
}

server_encode :: proc(message: ^Server_Message, data: []u8) -> []u8 {
  w := Writer {
    data = data,
  }
  switch &body in message {
  case Welcome:
    start := message_begin(&w, 1)
    put_number(&w, 1, u64(body.version))
    put_number(&w, 2, u64(body.you))
    message_end(&w, start)
  case Refusal:
    start := message_begin(&w, 2)
    put_number(&w, 1, u64(body.reason))
    put_number(&w, 2, u64(body.version))
    message_end(&w, start)
  case Roster:
    start := message_begin(&w, 3)
    for &player in body.players {
      inner := message_begin(&w, 1)
      put_number(&w, 1, u64(player.id))
      put_text(&w, 2, string(player.name[:]))
      put_number(&w, 3, u64(player.character))
      message_end(&w, inner)
    }
    message_end(&w, start)
  case Snapshot:
    start := message_begin(&w, 4)
    snapshot_encode(&w, &body)
    message_end(&w, start)
  case Speech:
    start := message_begin(&w, 5)
    put_number(&w, 1, u64(body.id))
    put_text(&w, 2, string(body.words[:]))
    message_end(&w, start)
  }
  return writer_result(&w)
}

@(private = "file")
snapshot_encode :: proc(w: ^Writer, snapshot: ^Snapshot) {
  put_number(w, 1, snapshot.tick)
  if len(snapshot.actors) > 0 {
    inner := message_begin(w, 2)
    for actor in snapshot.actors {
      bits := Actor_Bits {
        id            = actor.id,
        hex           = actor.hex,
        facing        = actor.facing,
        activity      = actor.activity,
        units         = actor.units,
        stride        = actor.stride,
        goal_plus_one = actor.goal_plus_one,
      }
      put_varint(w, u64(bits))
    }
    message_end(w, inner)
  }
  if len(snapshot.turns) > 0 {
    inner := message_begin(w, 3)
    for turn in snapshot.turns {
      put_varint(w, u64(u32(Turn_Bits{id = turn.id, facing = turn.facing})))
    }
    message_end(w, inner)
  }
  if camp, ok := &snapshot.camp.?; ok {
    inner := message_begin(w, 4)
    camp_encode(w, camp)
    message_end(w, inner)
  }
  if sky, ok := &snapshot.sky.?; ok {
    inner := message_begin(w, 5)
    sky_encode(w, sky)
    message_end(w, inner)
  }
}

@(private = "file")
camp_encode :: proc(w: ^Writer, camp: ^Camp) {
  if len(camp.uses) > 0 {
    inner := message_begin(w, 1)
    for count in camp.uses {
      put_varint(w, u64(count))
    }
    message_end(w, inner)
  }
  put_number(w, 2, u64(camp.lamp_on))
  put_number(w, 3, u64(camp.station))
  put_number(w, 4, u64(camp.flare_ticks))
  put_number(w, 5, u64(camp.pets))
  put_number(w, 6, u64(camp.alarm_ticks))
}

@(private = "file")
sky_encode :: proc(w: ^Writer, sky: ^Sky) {
  put_number(w, 1, u64(sky.day_start))
  put_number(w, 2, u64(sky.weather))
  put_number(w, 3, u64(sky.next))
  put_number(w, 4, u64(sky.clouds))
  put_number(w, 5, u64(sky.rain))
  put_number(w, 6, u64(sky.wind))
  put_number(w, 7, u64(sky.wetness))
  put_number(w, 8, u64(sky.strikes))
  put_number(w, 9, u64(sky.strike_age))
  put_number(w, 10, u64(sky.strike_away))
  put_number(w, 11, u64(sky.strike_side))
  put_number(w, 12, u64(sky.date_start))
}

server_decode :: proc(data: []u8, message: ^Server_Message) -> bool {
  message^ = nil
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    if field.wire != .Bytes {
      continue
    }
    switch field.number {
    case 1:
      message^ = welcome_decode(field.bytes) or_return
    case 2:
      message^ = refusal_decode(field.bytes) or_return
    case 3:
      message^ = roster_decode(field.bytes) or_return
    case 4:
      message^ = snapshot_decode(field.bytes) or_return
    case 5:
      message^ = speech_decode(field.bytes) or_return
    }
  }
  return message^ != nil
}

@(private = "file")
welcome_decode :: proc(data: []u8) -> (welcome: Welcome, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      welcome.version = number(field) or_return
    case 2:
      welcome.you = number(field) or_return
    }
  }
  return welcome, true
}

@(private = "file")
refusal_decode :: proc(data: []u8) -> (refusal: Refusal, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      value := number(field) or_return
      refusal.reason = Reason(value) if value < len(Reason) else .None
    case 2:
      refusal.version = number(field) or_return
    }
  }
  return refusal, true
}

@(private = "file")
roster_decode :: proc(data: []u8) -> (roster: Roster, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    if field.number != 1 {
      continue
    }
    player := player_decode(field) or_return
    if append(&roster.players, player) != 1 {
      return {}, false
    }
  }
  return roster, true
}

@(private = "file")
player_decode :: proc(outer: Field) -> (player: Player, ok: bool) {
  if outer.wire != .Bytes {
    return {}, false
  }
  r := Reader {
    data = outer.bytes,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      player.id = number(field) or_return
    case 2:
      player.name = text(field, Name) or_return
    case 3:
      player.character = number(field) or_return
    }
  }
  return player, true
}

@(private = "file")
snapshot_decode :: proc(data: []u8) -> (snapshot: Snapshot, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      if field.wire != .Varint {
        return {}, false
      }
      snapshot.tick = field.value
    case 2, 3:
      numbers_decode(field, &snapshot, field.number == 2) or_return
    case 4:
      snapshot.camp = camp_decode(field) or_return
    case 5:
      snapshot.sky = sky_decode(field) or_return
    }
  }
  return snapshot, true
}

@(private = "file")
speech_decode :: proc(data: []u8) -> (speech: Speech, ok: bool) {
  r := Reader {
    data = data,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      speech.id = number(field) or_return
    case 2:
      speech.words = text(field, Words) or_return
    }
  }
  return speech, true
}

@(private = "file")
numbers_decode :: proc(field: Field, snapshot: ^Snapshot, actors: bool) -> bool {
  if field.wire == .Varint {
    return number_add(snapshot, field.value, actors)
  }
  if field.wire != .Bytes {
    return false
  }
  r := Reader {
    data = field.bytes,
  }
  for has_field(&r) {
    value := take_varint(&r) or_return
    number_add(snapshot, value, actors) or_return
  }
  return true
}

@(private = "file")
number_add :: proc(snapshot: ^Snapshot, value: u64, actors: bool) -> bool {
  if !actors {
    if value >= 1 << 12 {
      return false
    }
    turn := Turn_Bits(u32(value))
    return append(&snapshot.turns, Turn{turn.id, turn.facing}) == 1
  }
  if value >= 1 << 55 {
    return false
  }
  bits := Actor_Bits(value)
  actor := Actor {
    id            = bits.id,
    hex           = bits.hex,
    facing        = bits.facing,
    activity      = bits.activity,
    units         = bits.units,
    stride        = bits.stride,
    goal_plus_one = bits.goal_plus_one,
  }
  return append(&snapshot.actors, actor) == 1
}

@(private = "file")
camp_decode :: proc(outer: Field) -> (camp: Camp, ok: bool) {
  if outer.wire != .Bytes {
    return {}, false
  }
  r := Reader {
    data = outer.bytes,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      uses_decode(field, &camp) or_return
    case 2:
      lit := number(field) or_return
      camp.lamp_on = lit != 0
    case 3:
      camp.station = number(field) or_return
    case 4:
      camp.flare_ticks = number(field) or_return
    case 5:
      camp.pets = number(field) or_return
    case 6:
      camp.alarm_ticks = number(field) or_return
    }
  }
  return camp, true
}

@(private = "file")
sky_decode :: proc(outer: Field) -> (sky: Sky, ok: bool) {
  if outer.wire != .Bytes {
    return {}, false
  }
  r := Reader {
    data = outer.bytes,
  }
  for has_field(&r) {
    field := take_field(&r) or_return
    switch field.number {
    case 1:
      sky.day_start = number(field) or_return
    case 2:
      sky.weather = number(field) or_return
    case 3:
      sky.next = number(field) or_return
    case 4:
      sky.clouds = number(field) or_return
    case 5:
      sky.rain = number(field) or_return
    case 6:
      sky.wind = number(field) or_return
    case 7:
      sky.wetness = number(field) or_return
    case 8:
      sky.strikes = number(field) or_return
    case 9:
      sky.strike_age = number(field) or_return
    case 10:
      sky.strike_away = number(field) or_return
    case 11:
      sky.strike_side = number(field) or_return
    case 12:
      sky.date_start = number(field) or_return
    }
  }
  return sky, true
}

@(private = "file")
uses_decode :: proc(field: Field, camp: ^Camp) -> bool {
  if field.wire == .Varint {
    value := number(field) or_return
    return append(&camp.uses, value) == 1
  }
  if field.wire != .Bytes {
    return false
  }
  r := Reader {
    data = field.bytes,
  }
  for has_field(&r) {
    value := take_varint(&r) or_return
    if value > u64(max(u32)) || append(&camp.uses, u32(value)) != 1 {
      return false
    }
  }
  return true
}

@(private = "file")
number :: proc(field: Field) -> (value: u32, ok: bool) {
  if field.wire != .Varint || field.value > u64(max(u32)) {
    return 0, false
  }
  return u32(field.value), true
}

@(private = "file")
text :: proc(field: Field, $T: typeid) -> (value: T, ok: bool) {
  if field.wire != .Bytes || len(field.bytes) > cap(value) {
    return {}, false
  }
  append(&value, ..field.bytes)
  return value, true
}

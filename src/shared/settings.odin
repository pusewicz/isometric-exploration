package shared

import "core:strings"
import "core:unicode/utf8"

VOLUME_STEPS :: 10

Volume :: enum u8 {
  Master,
  Effects,
  Music,
  Interface,
}

Language :: enum u8 {
  English,
  German,
  Polish,
}

@(rodata)
LANGUAGE_CODES := [Language]string {
  .English = "en",
  .German  = "de",
  .Polish  = "pl",
}

TEXT_SETTING_BYTES :: 256
SERVER_DEFAULT :: "localhost:8020"

Text_Setting :: struct {
  bytes: [TEXT_SETTING_BYTES]u8,
  size:  int,
}

Settings :: struct {
  volumes:     [Volume]int,
  full_screen: bool,
  potato:      bool,
  shake:       bool,
  language:    Language,
  keys:        [Action]int,
  buttons:     [Action]int,
  name:        Text_Setting,
  character:   int,
  server:      Text_Setting,
}

settings_default :: proc(language := Language.English) -> Settings {
  settings := Settings {
    volumes = {.Master = 8, .Effects = 10, .Music = 8, .Interface = 8},
    language = language,
    shake = true,
  }
  text_set(&settings.server, SERVER_DEFAULT)
  return settings
}

language_from_locale :: proc(locale: string) -> (language: Language, ok: bool) {
  end := strings.index_any(locale, "-_")
  code := locale if end < 0 else locale[:end]
  for known, candidate in LANGUAGE_CODES {
    if strings.equal_fold(code, known) {
      return candidate, true
    }
  }
  return .English, false
}

Character :: enum u8 {
  Drifter     = 0,
  Diver       = 1,
  Lamplighter = 2,
  Courier     = 3,
}

text_of :: proc(setting: ^Text_Setting) -> string {
  return string(setting.bytes[:setting.size])
}

text_set :: proc(setting: ^Text_Setting, text: string) {
  setting^ = {}
  text_add(setting, text, TEXT_SETTING_BYTES)
}

text_add :: proc(setting: ^Text_Setting, text: string, letters: int) {
  for letter in text {
    bytes, size := utf8.encode_rune(letter)
    full := utf8.rune_count_in_string(text_of(setting)) >= letters
    if full || setting.size + size > TEXT_SETTING_BYTES {
      return
    }
    if letter >= ' ' && letter != utf8.RUNE_ERROR {
      copy(setting.bytes[setting.size:], bytes[:size])
      setting.size += size
    }
  }
}

text_erase :: proc(setting: ^Text_Setting) {
  _, size := utf8.decode_last_rune_in_string(text_of(setting))
  setting.size -= size
  for &value in setting.bytes[setting.size:] {
    value = 0
  }
}

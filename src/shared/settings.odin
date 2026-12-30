package shared

import "core:strings"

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

Settings :: struct {
  volumes:     [Volume]int,
  full_screen: bool,
  language:    Language,
  keys:        [Action]int,
  buttons:     [Action]int,
}

settings_default :: proc(language := Language.English) -> Settings {
  return {volumes = {.Master = 8, .Effects = 10, .Music = 8, .Interface = 8}, language = language}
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

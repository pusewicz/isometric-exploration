#+build js
package platform

import "core:strings"

import "../../shared"
import "engine:page"

@(private = "file")
LANGUAGES_LIMIT :: 256

preferred_language :: proc() -> shared.Language {
  buffer: [LANGUAGES_LIMIT]u8
  size := page.page_languages(buffer[:])
  locales := string(buffer[:size])
  for locale in strings.split_iterator(&locales, ",") {
    if language, ok := shared.language_from_locale(locale); ok {
      return language
    }
  }
  return .English
}

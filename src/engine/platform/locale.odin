#+build !js
package platform

import "core:c"
import sdl "vendor:sdl3"

import "../../shared"

preferred_language :: proc() -> shared.Language {
  count: c.int
  locales := sdl.GetPreferredLocales(&count)
  defer sdl.free(locales)
  for locale in locales[:count] {
    if language, ok := shared.language_from_locale(string(locale.language)); ok {
      return language
    }
  }
  return .English
}

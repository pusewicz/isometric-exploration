#include <SDL3/SDL.h>
#include <SDL3/SDL_metal.h>

typedef struct {
  uint32_t kind;
  int32_t code;
  uint32_t id;
  uint32_t mods;
  float x;
  float y;
  float dx;
  float dy;
  bool down;
  bool repeats;
} sdl_event;

static size_t text_copy(const char *text, char *into, size_t limit) {
  if (text == NULL) {
    return 0;
  }
  size_t length = SDL_strlen(text);
  length = length < limit ? length : limit;
  SDL_memcpy(into, text, length);
  return length;
}

static uint64_t text_take(char *text, char *into, size_t limit) {
  size_t length = text_copy(text, into, limit);
  SDL_free(text);
  return length;
}

static uint64_t ids_take(uint32_t *found, int count, uint32_t *ids, size_t limit) {
  size_t length = found == NULL || count < 0 ? 0 : (size_t)count;
  length = length < limit ? length : limit;
  if (length > 0) {
    SDL_memcpy(ids, found, length * sizeof(uint32_t));
  }
  SDL_free(found);
  return length;
}

bool sdl_event_next(sdl_event *out, char *text, size_t limit, uint64_t *length) {
  SDL_Event event;
  *out = (sdl_event){0};
  *length = 0;
  if (!SDL_PollEvent(&event)) {
    return false;
  }
  out->kind = event.type;
  switch (event.type) {
  case SDL_EVENT_KEY_DOWN:
  case SDL_EVENT_KEY_UP:
    out->code = event.key.scancode;
    out->mods = event.key.mod;
    out->down = event.key.down;
    out->repeats = event.key.repeat;
    break;
  case SDL_EVENT_TEXT_INPUT:
    *length = text_copy(event.text.text, text, limit);
    break;
  case SDL_EVENT_MOUSE_MOTION:
    out->x = event.motion.x;
    out->y = event.motion.y;
    out->dx = event.motion.xrel;
    out->dy = event.motion.yrel;
    break;
  case SDL_EVENT_MOUSE_BUTTON_DOWN:
  case SDL_EVENT_MOUSE_BUTTON_UP:
    out->code = event.button.button;
    out->down = event.button.down;
    out->x = event.button.x;
    out->y = event.button.y;
    break;
  case SDL_EVENT_MOUSE_WHEEL:
    out->y = event.wheel.y;
    break;
  case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
  case SDL_EVENT_GAMEPAD_BUTTON_UP:
    out->code = event.gbutton.button;
    out->down = event.gbutton.down;
    break;
  case SDL_EVENT_GAMEPAD_ADDED:
  case SDL_EVENT_GAMEPAD_REMOVED:
    out->id = event.gdevice.which;
    break;
  default:
    break;
  }
  return true;
}

bool sdl_event_push(uint32_t kind) {
  SDL_Event event = {0};
  event.type = kind;
  return SDL_PushEvent(&event);
}

uint64_t sdl_displays(uint32_t *ids, size_t limit) {
  int count = 0;
  uint32_t *found = SDL_GetDisplays(&count);
  return ids_take(found, count, ids, limit);
}

uint64_t sdl_gamepads(uint32_t *ids, size_t limit) {
  int count = 0;
  uint32_t *found = SDL_GetGamepads(&count);
  return ids_take(found, count, ids, limit);
}

uint32_t sdl_gamepad_attach(void) {
  SDL_VirtualJoystickDesc desc;
  SDL_INIT_INTERFACE(&desc);
  desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
  desc.naxes = 6;
  desc.nbuttons = 15;
  return SDL_AttachVirtualJoystick(&desc);
}

uint64_t sdl_locale(uint32_t index, char *text, size_t limit) {
  int count = 0;
  SDL_Locale **locales = SDL_GetPreferredLocales(&count);
  uint64_t length = locales != NULL && (int)index < count ? text_copy(locales[index]->language, text, limit) : 0;
  SDL_free(locales);
  return length;
}

uint64_t sdl_clipboard(char *text, size_t limit) {
  return text_take(SDL_GetClipboardText(), text, limit);
}

uint64_t sdl_user_folder(const char *id, char *text, size_t limit) {
  return text_take(SDL_GetPrefPath(NULL, id), text, limit);
}

void sdl_message_show(const char *title, const char *message) {
  if (!SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, title, message, NULL)) {
    SDL_Log("%s", message);
  }
}

uint32_t sdl_surface_find(SDL_Window *window, uint64_t *first, uint64_t *second) {
  *first = 0;
  *second = 0;
#ifdef SDL_PLATFORM_MACOS
  SDL_MetalView view = SDL_Metal_CreateView(window);
  *first = (uint64_t)(uintptr_t)(view == NULL ? NULL : SDL_Metal_GetLayer(view));
  *second = (uint64_t)(uintptr_t)view;
  return *first == 0 ? 0 : 1;
#else
  SDL_PropertiesID properties = SDL_GetWindowProperties(window);
  const char *driver = SDL_GetCurrentVideoDriver();
  if (driver != NULL && SDL_strcmp(driver, "wayland") == 0) {
    *first = (uint64_t)(uintptr_t)SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER, NULL);
    *second = (uint64_t)(uintptr_t)SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, NULL);
    return 2;
  }
  if (driver != NULL && SDL_strcmp(driver, "x11") == 0) {
    *first = (uint64_t)(uintptr_t)SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, NULL);
    *second = (uint64_t)SDL_GetNumberProperty(properties, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0);
    return 3;
  }
  *first = (uint64_t)(uintptr_t)SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_WIN32_INSTANCE_POINTER, NULL);
  *second = (uint64_t)(uintptr_t)SDL_GetPointerProperty(properties, SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL);
  return *second == 0 ? 0 : 4;
#endif
}

void sdl_surface_drop(uint32_t kind, uint64_t second) {
#ifdef SDL_PLATFORM_MACOS
  if (kind == 1) {
    SDL_Metal_DestroyView((SDL_MetalView)(uintptr_t)second);
  }
#else
  (void)kind;
  (void)second;
#endif
}

bool sdl_icon_set(SDL_Window *window, const uint8_t *png, size_t length) {
  SDL_Surface *picture = SDL_LoadPNG_IO(SDL_IOFromConstMem(png, length), true);
  bool done = picture != NULL && SDL_SetWindowIcon(window, picture);
  SDL_DestroySurface(picture);
  return done;
}

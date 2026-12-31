#+build !js
package platform

import "core:c"
import "core:log"
import "core:strings"
import sdl "vendor:sdl3"

MACOS_APP_RESOURCES :: ".app/Contents/Resources/"

Window_Desc :: struct {
  title:   string,
  id:      string,
  version: string,
  size:    [2]int,
  minimum: [2]int,
  on_top:  bool,
  icon:    []u8,
}

window_run :: proc(window: ^Window, desc: Window_Desc, callbacks: Callbacks) -> bool {
  window.callbacks = callbacks
  window.saved_context = context
  defer window_destroy(window)
  window_create(window, desc) or_return
  defer callbacks.stop(callbacks.user_data)
  callbacks.start(callbacks.user_data, window) or_return
  if !sdl.AddEventWatch(on_event, window) || !sdl.ShowWindow(window.handle) {
    log.errorf("Cannot show the window: %s", sdl.GetError())
    return false
  }
  defer sdl.RemoveEventWatch(on_event, window)

  for !window.quit_requested {
    poll_events(window)
    if !window.quit_requested {
      callbacks.frame(callbacks.user_data, window)
    }
  }
  return !window.failed
}

window_set_full_screen :: proc(window: ^Window, full_screen: bool) {
  if !sdl.SetWindowFullscreen(window.handle, full_screen) {
    log.warnf("Cannot change the full screen mode: %s", sdl.GetError())
  }
}

window_hide_pointer :: proc(window: ^Window, hidden: bool) {
  if window.pointer_hidden == hidden {
    return
  }
  changed := sdl.HideCursor() if hidden else sdl.ShowCursor()
  if !changed {
    log.warnf("Cannot change the pointer: %s", sdl.GetError())
  }
  window.pointer_hidden = hidden
}

window_set_typing :: proc(window: ^Window, typing: bool) {
  if window.typing == typing {
    return
  }
  changed := sdl.StartTextInput(window.handle) if typing else sdl.StopTextInput(window.handle)
  if !changed {
    log.warnf("Cannot change the text input: %s", sdl.GetError())
  }
  window.typing = typing
  window.devices = {}
}

@(private)
window_paste :: proc(window: ^Window) {
  text := sdl.GetClipboardText()
  if text != nil {
    clear(&window.input.typed)
    append(&window.input.typed, string(cstring(text)))
    window.input.pasted = true
    sdl.free(text)
  }
}

user_directory :: proc(id: string, allocator := context.allocator) -> (path: string, ok: bool) {
  directory := sdl.GetPrefPath(nil, strings.clone_to_cstring(id, context.temp_allocator))
  if directory == nil {
    log.errorf("Cannot find the folder for user data: %s", sdl.GetError())
    return "", false
  }
  defer sdl.free(directory)
  return strings.clone(string(cstring(directory)), allocator), true
}

window_is_visible :: proc(window: ^Window) -> bool {
  return sdl.GetWindowFlags(window.handle) & {.HIDDEN, .MINIMIZED, .OCCLUDED} == {}
}

window_size :: proc(window: ^Window) -> [2]int {
  width, height: c.int
  if !sdl.GetWindowSizeInPixels(window.handle, &width, &height) {
    return {}
  }
  return {int(width), int(height)}
}

show_failure :: proc(title, message: string) {
  shown := sdl.ShowSimpleMessageBox(
    {.ERROR},
    strings.clone_to_cstring(title, context.temp_allocator),
    strings.clone_to_cstring(message, context.temp_allocator),
    nil,
  )
  if !shown {
    log.error(message)
  }
}

@(private = "file")
window_create :: proc(window: ^Window, desc: Window_Desc) -> bool {
  title := strings.clone_to_cstring(desc.title, context.temp_allocator)
  version := strings.clone_to_cstring(desc.version, context.temp_allocator)
  id := strings.clone_to_cstring(desc.id, context.temp_allocator)
  if !sdl.SetAppMetadata(title, version, id) || !sdl.Init({.VIDEO, .GAMEPAD}) {
    log.errorf("Cannot start SDL: %s", sdl.GetError())
    return false
  }
  flags := sdl.WindowFlags{.HIDDEN, .RESIZABLE, .HIGH_PIXEL_DENSITY}
  if desc.on_top {
    flags += {.ALWAYS_ON_TOP}
  }
  window.handle = sdl.CreateWindow(title, c.int(desc.size.x), c.int(desc.size.y), flags)
  if window.handle == nil {
    log.errorf("Cannot create the window: %s", sdl.GetError())
    return false
  }
  when ODIN_OS != .Windows {
    if !strings.has_suffix(string(sdl.GetBasePath()), MACOS_APP_RESOURCES) {
      window_set_icon(window, desc.icon)
    }
  }
  return display_start(window, desc.size, desc.minimum)
}

@(private = "file")
window_set_icon :: proc(window: ^Window, png: []u8) {
  picture := sdl.LoadPNG_IO(sdl.IOFromConstMem(raw_data(png), len(png)), true)
  defer sdl.DestroySurface(picture)
  if picture == nil || !sdl.SetWindowIcon(window.handle, picture) {
    log.warnf("Cannot set the icon of the window: %s", sdl.GetError())
  }
}

@(private = "file")
window_destroy :: proc(window: ^Window) {
  sdl.CloseGamepad(window.gamepad)
  sdl.DestroyWindow(window.handle)
  sdl.Quit()
  window.gamepad = nil
  window.handle = nil
}

@(private)
poll_events :: proc(window: ^Window) {
  event: sdl.Event
  display_changed := false
  for sdl.PollEvent(&event) {
    #partial switch event.type {
    case .WINDOW_DISPLAY_CHANGED, .WINDOW_DISPLAY_SCALE_CHANGED:
      display_changed = true
    case .QUIT, .WINDOW_CLOSE_REQUESTED:
      window_quit(window)
    case:
      display_changed |= event.type == .WINDOW_RESTORED || event.type == .WINDOW_LEAVE_FULLSCREEN
      input_handle_event(window, event)
    }
  }
  if display_changed {
    display_follow(window)
  }
  input_poll_gamepad(window)
}

@(private = "file")
on_event :: proc "c" (user_data: rawptr, event: ^sdl.Event) -> bool {
  window := (^Window)(user_data)
  live_resize := event.type == .WINDOW_EXPOSED && event.window.data1 != 0
  if live_resize && !window.quit_requested {
    context = window.saved_context
    window.callbacks.frame(window.callbacks.user_data, window)
  }
  return true
}

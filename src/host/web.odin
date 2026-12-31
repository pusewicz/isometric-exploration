#+build js
package main

import "base:runtime"
import "core:encoding/endian"
import "core:fmt"
import "core:log"
import "core:mem"
import "core:strings"
import "core:time"

import "../module"
import "../passes"
import "../protocol"
import "../shared"
import "engine:audio"
import "engine:gpu"
import "engine:page"
import "engine:physics"
import "engine:platform"
import "engine:renderer"

CANVAS :: "picture"
MOST_DOWNLOADS :: 3
SETTINGS_NAME :: "settings"
SAVE_NAME :: "save"
SAVE_HEADER :: size_of(u32)
SETTINGS_LIMIT :: 8 * 1024
RECORD_RATE :: 60

Loading :: enum u8 {
  Missing,
  Requested,
  Ready,
}

Module :: struct {
  api:  shared.Api,
  game: rawptr,
  view: rawptr,
}

Link :: struct {}

App :: struct {
  options:       struct {
    mute: bool,
    bot:  bool,
    shot: bool,
    from: f64,
    seed: u64,
  },
  ctx:           runtime.Context,
  window:        platform.Window,
  renderer:      renderer.Renderer,
  passes:        passes.Passes,
  audio:         audio.Audio,
  physics:       physics.World,
  module:        Module,
  clock:         Clock,
  frame:         shared.Frame,
  settings:      shared.Settings,
  tweak:         Tweak_Panel,
  drag:          Drag,
  loading:       [shared.Scene_Id]Loading,
  parts:         [shared.Scene_Id][shared.Model_Part]Loading,
  loading_shown: bool,
  waiting:       bool,
  save_revision: int,
  online:        Online,
  told:          shared.Online_Status,
  message:       [protocol.SERVER_MESSAGE_LIMIT]u8,
  started:       bool,
  starting:      bool,
  stopped:       bool,
}

@(private = "file")
app: ^App

main :: proc() {
  context.logger = log.create_console_logger(.Info, {.Level})
  app = new(App)
  app.ctx = context
  app.options.seed = u64(page.page_option("seed", 1))
  app.options.from = page.page_option("from", 0)
  app.options.bot = page.page_option("bot", 0) != 0
  app.options.shot = page.page_option("shot", 0) != 0
  app.options.mute = page.page_option("mute", 0) != 0
  app.tweak.open = page.page_option("tweaks", 0) != 0
  gpu.device_request("#" + CANVAS)
}

@(export)
step :: proc "c" (seconds: f64) -> bool {
  if app == nil || app.stopped {
    return false
  }
  context = app.ctx
  defer free_all(context.temp_allocator)
  switch gpu.device_state() {
  case .Waiting:
    return true
  case .Failed:
    page.page_fail(gpu.device_failure())
    return false
  case .Ready:
  }
  if !app.started {
    if !app_start() {
      page.page_fail("The game cannot start in this browser.")
      return false
    }
    app.started = true
  }
  if app.options.shot {
    return app_shot()
  }
  app_frame(seconds)
  return !app.stopped
}

@(private = "file")
app_start :: proc() -> bool {
  renderer.renderer_init(&app.renderer)
  passes.passes_init(&app.passes, &app.renderer) or_return
  module_start(&app.module, module.module_api(), app.options.seed)
  passes.passes_load(&app.passes, &app.renderer, app.module.api.assets.picture) or_return
  audio.audio_set_names(&app.audio, app.module.api.assets.names)
  app.settings = load_settings()
  app.settings.full_screen = false
  if !app.options.shot {
    load_game()
    platform.window_open(&app.window, CANVAS)
    if !app.options.bot && page.page_option("alone", 0) == 0 {
      if page.page_invited() {
        online_ask(app)
      } else {
        app.starting = true
      }
    }
  }
  app_apply_settings(app, &app.window)
  log.infof("GPU: %s", gpu.device_name())
  return true
}

@(private = "file")
module_start :: proc(m: ^Module, api: shared.Api, seed: u64) {
  m.api = api
  m.game = block_allocate(api.game)
  m.view = block_allocate(api.view)
  api.game_init(m.game, seed)
  api.view_init(m.view, m.game)
}

@(private = "file")
block_allocate :: proc(block: shared.Memory_Block) -> rawptr {
  memory, error := mem.alloc(block.size, block.align)
  assert(error == nil, "There is no memory for the state")
  return memory
}

@(private = "file")
app_frame :: proc(seconds: f64) {
  window := &app.window
  platform.window_poll_gamepad(window)
  input := platform.window_take_input(window)
  input.touch = page.page_touch()
  input.touch_density = platform.window_touch_density()
  input.screen_fixed = page.page_screen_fixed()
  if captured, ok := input.captured.?; ok {
    platform.bindings_assign(&app.settings, captured)
    platform.window_set_bindings(window, &app.settings)
    store_settings()
  }
  if full_screen, ok := input.full_screen.?; ok {
    app.settings.full_screen = full_screen
  }
  if input.tweak {
    app.tweak.open = !app.tweak.open
  }
  if input.timing {
    app.tweak.timing.open = !app.tweak.timing.open
  }
  tweak_aim(&app.tweak, input.pointer)
  drag_update(&app.drag, app.tweak.hovered, is_on_console(app, input.pointer), &input)
  upright := page.page_upright()
  if upright {
    input.pressed = {}
  }
  previous := app.settings
  size := platform.window_size(window)
  if size.x <= 0 || size.y <= 0 {
    return
  }
  online_update(app)
  tell_page()
  app.online.asking = page.page_join_asking()
  app_update(
    app,
    input,
    platform.window_prompts(window),
    0 if app.waiting || upright else seconds,
    shared.picture_layout(size, touch_density = input.touch_density),
  )
  if app.settings != previous {
    app_apply_settings(app, window)
    if app.settings.full_screen != previous.full_screen {
      platform.window_set_full_screen(window, app.settings.full_screen)
    }
    store_settings()
  }
  online_request(app)
  window.capture = app.frame.capture
  window.enter_says = app.frame.enter_says
  platform.window_hide_pointer(window, app.frame.hides_pointer)
  audio.audio_set_output_active(&app.audio, window.away == {} && !upright)
  store_game()
  scene := app.frame.stage.scene
  request_scene(scene)
  request_parts(scene, app.frame.stage.needed, app.frame.stage.wanted)
  app.waiting = app.frame.stage.waiting
  app.waiting |= !passes.passes_ready(&app.passes, scene)
  if app.waiting != app.loading_shown {
    app.loading_shown = app.waiting
    page.page_show_loading(app.waiting)
  }
  if app.waiting || upright {
    return
  }
  present(size)
}

@(private = "file")
app_shot :: proc() -> bool {
  size := platform.window_size(&app.window)
  layout := shared.picture_layout(size, touch_density = platform.window_touch_density())
  app_update(app, {}, platform.window_prompts(&app.window), 0, layout)
  scene := app.frame.stage.scene
  waiting := app.frame.stage.waiting
  waiting |= !passes.passes_ready(&app.passes, scene)
  waiting |= app.module.api.assets.picture.scenes[scene].loaded != ~{}
  if waiting && !app.options.bot {
    request_scene(scene)
    request_parts(scene, ~{}, {})
    return true
  }
  m := &app.module
  m.api.game_init(m.game, app.options.seed)
  m.api.view_init(m.view, m.game)
  app.clock = {}
  for _ in 0 ..= int(app.options.from * RECORD_RATE + 0.5) {
    app_update(app, {}, platform.window_prompts(&app.window), 1.0 / f64(RECORD_RATE), layout)
  }
  if !app.frame.stage.waiting {
    present(size)
  }
  status := m.api.game_status(m.game)
  page.page_show_loading(false)
  page.page_report(
    fmt.tprintf("tick %d, hash %x, errors %d", status.tick, status.hash, gpu.device_errors()),
  )
  return false
}

@(private = "file")
present :: proc(size: [2]int) {
  target, result := renderer.window_begin(&app.renderer, size)
  if result == .Skipped {
    return
  }
  presented := false
  if result == .Ready {
    start := time.tick_now()
    drawn := passes.passes_draw(
      &app.passes,
      &app.renderer,
      &target,
      &app.frame.picture,
      app.tweak.sprites[:],
    )
    timing_add_since(&app.tweak.timing, "Drawing commands", start)
    presented = renderer.window_end(&target) && drawn
  }
  if !presented {
    app.stopped = true
    page.page_fail("The game cannot draw in this browser.")
  }
}

step_game :: proc(app: ^App, input: shared.Input) -> bool {
  m := &app.module
  tick_input := input
  tick_input.pressed, tick_input.order = clock_take(&app.clock)
  tick_input.zoom = app.clock.zoom
  app.clock.zoom = 0
  if app.options.bot {
    tick_input = m.api.game_bot(m.game)
  }
  m.api.game_step(m.game, tick_input)
  return true
}

@(private = "file")
request_scene :: proc(scene: shared.Scene_Id) {
  if app.loading[scene] == .Missing {
    app.loading[scene] = .Requested
    page.page_load_scene(i32(scene), scene_name(scene))
  }
}

@(private = "file")
request_parts :: proc(scene: shared.Scene_Id, needed, wanted: shared.Model_Parts) {
  parts := &app.parts[scene]
  running := 0
  for state in parts {
    running += 1 if state == .Requested else 0
  }
  for group in ([?]shared.Model_Parts{needed, wanted, ~{}}) {
    for part in group {
      if running >= MOST_DOWNLOADS {
        return
      }
      if parts[part] == .Missing {
        parts[part] = .Requested
        running += 1
        page.page_load_part(i32(scene), scene_name(scene), i32(part), part_name(part))
      }
    }
    if needed - app.module.api.assets.picture.scenes[scene].loaded != {} {
      return
    }
  }
}

@(private = "file")
scene_name :: proc(scene: shared.Scene_Id) -> string {
  return strings.to_lower(fmt.tprint(scene), context.temp_allocator)
}

@(private = "file")
part_name :: proc(part: shared.Model_Part) -> string {
  return strings.to_lower(fmt.tprint(part), context.temp_allocator)
}

@(export)
web_allocate :: proc "c" (size: int) -> rawptr {
  context = app.ctx
  memory, error := mem.alloc(size)
  return memory if error == nil else nil
}

@(export)
web_scene_loaded :: proc "c" (
  scene: i32,
  models: [^]u8,
  models_size: int,
  textures: [^]u8,
  textures_size: int,
) {
  context = app.ctx
  defer free_all(context.temp_allocator)
  id := shared.Scene_Id(scene)
  assets := app.module.api.assets.picture.scenes[id]
  assets.models = models[:models_size]
  assets.textures = textures[:textures_size]
  if !passes.passes_load_scene(&app.passes, &app.renderer, id, assets) {
    app.stopped = true
    page.page_fail("The scene is damaged. Load the page again.")
    return
  }
  mem.free(textures)
  assets.textures = nil
  for &bytes, part in assets.parts {
    if len(bytes) > 0 {
      mem.free(raw_data(bytes))
      bytes = nil
      assets.loaded += {part}
    }
  }
  app.module.api.assets.picture.scenes[id] = assets
  app.loading[id] = .Ready
}

@(export)
web_part_loaded :: proc "c" (scene, part: i32, models: [^]u8, models_size: int) {
  context = app.ctx
  defer free_all(context.temp_allocator)
  id, loaded := shared.Scene_Id(scene), shared.Model_Part(part)
  assets := &app.module.api.assets.picture.scenes[id]
  assets.parts[loaded] = models[:models_size]
  app.parts[id][loaded] = .Ready
  if app.loading[id] != .Ready {
    return
  }
  if !passes.passes_load_part(&app.passes, &app.renderer, id, loaded, assets^) {
    app.stopped = true
    page.page_fail("The scene is damaged. Load the page again.")
    return
  }
  mem.free(models)
  assets.parts[loaded] = nil
  assets.loaded += {loaded}
}

@(export)
web_part_failed :: proc "c" (scene, part: i32) {
  context = app.ctx
  app.parts[shared.Scene_Id(scene)][shared.Model_Part(part)] = .Missing
}

@(export)
web_scene_failed :: proc "c" (scene: i32) {
  context = app.ctx
  app.loading[shared.Scene_Id(scene)] = .Missing
}

@(private = "file")
tell_page :: proc() {
  if app.told != app.online.status {
    app.told = app.online.status
    page.page_join_result(i32(app.told.state), i32(app.told.refusal))
  }
}

link_open :: proc(link: ^Link, server: string) -> bool {
  return page.page_socket_open(server)
}

link_state :: proc(link: ^Link) -> Link_State {
  return Link_State(clamp(page.page_socket_state(), 0, i32(len(Link_State) - 1)))
}

link_update :: proc(app: ^App, link: ^Link) {
}

link_send :: proc(link: ^Link, data: []u8) {
  page.page_socket_send(data)
}

link_close :: proc(link: ^Link) {
  page.page_socket_close()
}

online_ask :: proc(app: ^App) {
  settings := &app.settings
  page.page_join_ask(
    shared.text_of(&settings.name),
    i32(settings.character),
    shared.text_of(&settings.server),
  )
}

online_ask_words :: proc(app: ^App) {
  page.page_say_ask(protocol.WORDS_LETTERS)
}

online_begin :: proc(app: ^App) {
}

restore_game :: proc(app: ^App) {
  load_game()
  app.save_revision = app.module.api.game_status(app.module.game).save_revision
}

@(export)
web_join :: proc "c" (
  name: [^]u8,
  name_size: int,
  character: i32,
  server: [^]u8,
  server_size: int,
) {
  context = app.ctx
  defer free_all(context.temp_allocator)
  shared.text_set(&app.settings.name, string(name[:name_size]))
  shared.text_set(&app.settings.server, string(server[:server_size]))
  app.settings.character = clamp(int(character), 0, len(shared.Character) - 1)
  store_settings()
  mem.free(name)
  mem.free(server)
  app.told = {}
  online_join(app)
}

@(export)
web_say :: proc "c" (words: [^]u8, size: int) -> bool {
  context = app.ctx
  defer free_all(context.temp_allocator)
  defer mem.free(words)
  return app.module.api.game_say(app.module.game, string(words[:size]))
}

@(export)
web_leave :: proc "c" () {
  context = app.ctx
  defer free_all(context.temp_allocator)
  online_leave(app, {})
}

@(export)
web_message_buffer :: proc "c" (size: int) -> rawptr {
  return raw_data(app.message[:]) if size <= len(app.message) else nil
}

@(export)
web_message :: proc "c" (size: int) {
  context = app.ctx
  defer free_all(context.temp_allocator)
  online_take(app, app.message[:size])
}

@(export)
web_full_screen :: proc "c" (on: bool) {
  if app != nil {
    context = app.ctx
    platform.window_full_screen_changed(&app.window, on)
  }
}

@(private = "file")
load_settings :: proc() -> shared.Settings {
  buffer := make([]u8, SETTINGS_LIMIT, context.temp_allocator)
  size := page.page_stored(SETTINGS_NAME, buffer)
  language := shared.Language.English if app.options.shot else platform.preferred_language()
  return settings_parse(string(buffer[:max(size, 0)]), language)
}

@(private = "file")
store_settings :: proc() {
  page.page_store(SETTINGS_NAME, transmute([]u8)settings_format(&app.settings))
}

@(private = "file")
load_game :: proc() {
  m := &app.module
  buffer := make([]u8, SAVE_HEADER + m.api.save.size, context.temp_allocator)
  if page.page_stored(SAVE_NAME, buffer) != i32(len(buffer)) {
    return
  }
  version := endian.unchecked_get_u32le(buffer)
  if version != m.api.save.version || !m.api.game_load(m.game, version, buffer[SAVE_HEADER:]) {
    log.warn("The saved game is not usable")
    return
  }
  m.api.view_init(m.view, m.game)
  app.save_revision = m.api.game_status(m.game).save_revision
}

@(private = "file")
store_game :: proc() {
  m := &app.module
  revision := m.api.game_status(m.game).save_revision
  if revision == app.save_revision {
    return
  }
  app.save_revision = revision
  buffer := make([]u8, SAVE_HEADER + m.api.save.size, context.temp_allocator)
  endian.unchecked_put_u32le(buffer, m.api.save.version)
  m.api.game_save(m.game, buffer[SAVE_HEADER:])
  page.page_store(SAVE_NAME, buffer)
}

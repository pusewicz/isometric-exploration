package view

import "core:math"
import "core:unicode/utf8"

import "../game"
import "../protocol"
import "../shared"

@(private = "file")
TITLE_HEIGHT :: 12
@(private = "file")
LEAST_ROW_HEIGHT :: GLYPH_EXTENT.y + 1
@(private = "file")
MOST_ROW_HEIGHT :: 14
@(private)
MOST_TOUCH_ROW_HEIGHT :: 22
@(private = "file")
VOLUME_STEP :: 6
@(private = "file")
VALUE_GAP :: 6

Page :: enum {
  Closed,
  Start,
  Main,
  Settings,
  Controls,
  Together,
  Debug,
}

Menu :: struct {
  page:    Page,
  item:    int,
  waiting: bool,
  first:   Page,
}

@(private = "file")
Item :: enum {
  Continue,
  Settings,
  Controls,
  Together,
  Debug,
  Quit,
  Master,
  Effects,
  Music,
  Interface,
  Full_Screen,
  Potato,
  Shake,
  Language,
  Up,
  Down,
  Left,
  Right,
  Primary,
  Menu,
  Center,
  Time,
  Turn,
  Reload,
  End_Turn,
  Say,
  Reset_Controls,
  Sliders,
  Times,
  Fps,
  Name,
  Character,
  Server,
  Join,
  Alone,
  Back,
}

#assert(int(Item.Full_Screen) - int(Item.Master) == len(shared.Volume))
#assert(int(Item.Reset_Controls) - int(Item.Up) == len(shared.Action))
#assert(int(Item.Name) - int(Item.Sliders) == len(shared.Overlay))

@(private = "file", rodata)
START_ITEMS := [?]Item{.Alone, .Together, .Settings, .Controls, .Debug, .Quit}

@(private = "file", rodata)
PAGE_TITLES := [Page]Text {
  .Closed   = .Paused,
  .Start    = .Title,
  .Main     = .Paused,
  .Settings = .Settings,
  .Controls = .Controls,
  .Together = .Together,
  .Debug    = .Debug,
}

@(private = "file", rodata)
ITEM_TEXTS := [Item]Text {
  .Continue       = .Continue,
  .Alone          = .Alone,
  .Together       = .Together,
  .Settings       = .Settings,
  .Controls       = .Controls,
  .Debug          = .Debug,
  .Sliders        = .Sliders,
  .Times          = .Times,
  .Fps            = .Fps,
  .Quit           = .Quit,
  .Master         = .Volume_Master,
  .Effects        = .Volume_Effects,
  .Music          = .Volume_Music,
  .Interface      = .Volume_Interface,
  .Full_Screen    = .Full_Screen,
  .Potato         = .Potato,
  .Shake          = .Shake,
  .Language       = .Language,
  .Up             = .Action_Up,
  .Down           = .Action_Down,
  .Left           = .Action_Left,
  .Right          = .Action_Right,
  .Primary        = .Action_Primary,
  .Menu           = .Action_Menu,
  .Center         = .Action_Center,
  .Time           = .Action_Time,
  .Turn           = .Action_Turn,
  .Reload         = .Action_Reload,
  .End_Turn       = .Action_End_Turn,
  .Say            = .Action_Say,
  .Reset_Controls = .Reset_Controls,
  .Name           = .Name,
  .Character      = .Character,
  .Server         = .Server,
  .Join           = .Join,
  .Back           = .Back,
}

@(private = "file", rodata)
CHARACTER_TEXTS := [game.Character]Text {
  .Drifter     = .Drifter,
  .Diver       = .Diver,
  .Lamplighter = .Lamplighter,
  .Courier     = .Courier,
}

@(private, rodata)
REFUSED_TEXTS := [shared.Online_Refusal]Text {
  .None       = .Together_Lost,
  .Version    = .Refused_Version,
  .Name       = .Refused_Name,
  .Name_Taken = .Refused_Taken,
  .Character  = .Refused_Character,
  .Full       = .Refused_Full,
  .Server_Old = .Refused_Server_Old,
}

@(private = "file")
page_items :: proc(page: Page) -> (first, last: Item) {
  switch page {
  case .Closed, .Start, .Main:
    return .Continue, .Debug when ODIN_OS == .JS else .Quit
  case .Settings:
    return .Master, .Language
  case .Controls:
    return .Up, .Reset_Controls
  case .Together:
    return .Name, .Join
  case .Debug:
    return .Sliders, .Fps
  }
  return
}

@(private = "file")
overlay_of :: proc(item: Item) -> shared.Overlay {
  return shared.Overlay(int(item) - int(Item.Sliders))
}

@(private = "file")
item_count :: proc(page: Page) -> int {
  if page == .Start {
    return len(START_ITEMS) - 1 when ODIN_OS == .JS else len(START_ITEMS)
  }
  first, last := page_items(page)
  count := int(last) - int(first) + 1
  return count if page == .Main else count + 1
}

@(private = "file")
item_at :: proc(page: Page, index: int) -> Item {
  if page == .Start {
    return START_ITEMS[index]
  }
  first, last := page_items(page)
  item := Item(int(first) + index)
  return item if item <= last else .Back
}

menu_update :: proc(
  menu: ^Menu,
  input: ^shared.View_Input,
  console: ^Console,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  before := menu^
  previous_settings := settings^
  if input.starting {
    page_open(menu, .Start)
  } else if menu.waiting {
    menu.waiting = !input.captured
  } else if (menu.page == .Together || menu.page == .Start) && input.online.state == .Playing {
    menu^ = {}
  } else if menu.page == .Closed {
    if input.interrupted || .Menu in input.pressed {
      page_open(menu, .Main)
    }
  } else if .Menu in input.pressed {
    go_back(menu)
  } else {
    typing_update(menu, input, settings)
    count := item_count(menu.page)
    if .Up in input.pressed {
      menu.item = (menu.item + count - 1) % count
    }
    if .Down in input.pressed {
      menu.item = (menu.item + 1) % count
    }
    if row, ok := menu_row(menu, console); ok && console.clicked {
      click_item(menu, row, input, console, settings, frame)
    }
    step := int(.Right in input.pressed) - int(.Left in input.pressed)
    confirmed := .Primary in input.pressed
    if menu^ == before && (step != 0 || confirmed) {
      use_item(menu, step, confirmed, input, settings, frame)
    }
  }
  asking := input.asking || frame.online == .Join
  frame.paused = (menu.page != .Closed || asking) && input.online.state != .Playing
  frame.typing = is_typing(menu)
  if menu.waiting {
    first, _ := page_items(.Controls)
    frame.capture = shared.Action(int(item_at(.Controls, menu.item)) - int(first))
  }
  changed := menu^ != before || settings^ != previous_settings || frame.overlays != {}
  if !input.interrupted && !input.starting && changed {
    shared.frame_sound(frame, int(Sound.Click), group = .Interface, gain = 0.3)
  }
}

@(private = "file")
is_typing :: proc(menu: ^Menu) -> bool {
  if menu.page != .Together {
    return false
  }
  item := item_at(menu.page, menu.item)
  return item == .Name || item == .Server
}

@(private = "file")
typing_update :: proc(menu: ^Menu, input: ^shared.View_Input, settings: ^shared.Settings) {
  if !is_typing(menu) {
    return
  }
  setting, letters := &settings.name, protocol.NAME_LETTERS
  if item_at(menu.page, menu.item) == .Server {
    setting, letters = &settings.server, shared.TEXT_SETTING_BYTES
  }
  for _ in 0 ..< input.erased {
    shared.text_erase(setting)
  }
  if input.pasted {
    setting^ = {}
  }
  shared.text_add(setting, string(input.typed[:]), letters)
}

@(private = "file")
click_item :: proc(
  menu: ^Menu,
  row: int,
  input: ^shared.View_Input,
  console: ^Console,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  menu.item = row
  item := item_at(menu.page, row)
  if item < .Master || item > .Interface {
    use_item(menu, 0, true, input, settings, frame)
    return
  }
  place := console.pointer.? or_else {}
  right := console.glass.position.x + console.glass.size.x
  left := right - shared.VOLUME_STEPS * VOLUME_STEP
  if place.x < left {
    return
  }
  steps := int(math.floor((place.x - left) / VOLUME_STEP)) + 1
  volume := shared.Volume(int(item) - int(Item.Master))
  settings.volumes[volume] = min(steps, shared.VOLUME_STEPS)
}

@(private = "file")
menu_row :: proc(menu: ^Menu, console: ^Console) -> (row: int, ok: bool) {
  for index in 0 ..< item_count(menu.page) {
    if console_points_at(console, item_box(menu.page, console, index)) {
      return index, true
    }
  }
  return 0, false
}

@(private = "file")
item_box :: proc(page: Page, console: ^Console, index: int) -> Box {
  room := (console.glass.size.y - TITLE_HEIGHT) / f32(item_count(page))
  most: f32 = MOST_TOUCH_ROW_HEIGHT if console.touch else MOST_ROW_HEIGHT
  height := clamp(math.floor(room), LEAST_ROW_HEIGHT, most)
  corner := console.glass.position + {-1, TITLE_HEIGHT + f32(index) * height}
  return {corner, {console.glass.size.x + 2, height}}
}

@(private = "file")
page_open :: proc(menu: ^Menu, page: Page) {
  first := page if page == .Start || page == .Main else menu.first
  menu^ = {
    page  = page,
    first = first,
  }
}

@(private = "file")
go_back :: proc(menu: ^Menu) {
  item: Item
  switch menu.page {
  case .Closed, .Start, .Main:
    menu^ = {}
    return
  case .Settings:
    item = .Settings
  case .Controls:
    item = .Controls
  case .Together:
    item = .Together
  case .Debug:
    item = .Debug
  }
  page_open(menu, .Start if menu.first == .Start else .Main)
  for index in 0 ..< item_count(menu.page) {
    if item_at(menu.page, index) == item {
      menu.item = index
    }
  }
}

@(private = "file")
use_item :: proc(
  menu: ^Menu,
  step: int,
  confirmed: bool,
  input: ^shared.View_Input,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  item := item_at(menu.page, menu.item)
  switch item {
  case .Continue, .Alone, .Back:
    if confirmed {
      go_back(menu)
    }
  case .Together:
    if !confirmed {
      return
    }
    if input.online.state == .Playing {
      frame.online = .Leave
      menu^ = {}
    } else if ODIN_OS == .JS {
      frame.online = .Join
      menu^ = {}
    } else {
      page_open(menu, .Together)
    }
  case .Name, .Server:
    if confirmed {
      menu.item += 1
    }
  case .Character:
    count := len(game.Character)
    settings.character = (settings.character + (step if step != 0 else 1) + count) % count
  case .Join:
    if confirmed && input.online.state != .Joining {
      frame.online = .Join
    }
  case .Settings:
    if confirmed {
      page_open(menu, .Settings)
    }
  case .Controls:
    if confirmed {
      page_open(menu, .Controls)
    }
  case .Debug:
    if confirmed {
      page_open(menu, .Debug)
    }
  case .Sliders, .Times, .Fps:
    frame.overlays = {overlay_of(item)}
  case .Quit:
    frame.quit = confirmed
  case .Master, .Effects, .Music, .Interface:
    volume := &settings.volumes[shared.Volume(int(item) - int(Item.Master))]
    volume^ = clamp(volume^ + step, 0, shared.VOLUME_STEPS)
  case .Full_Screen:
    if !input.screen_fixed {
      settings.full_screen = !settings.full_screen
    }
  case .Potato:
    settings.potato = !settings.potato
  case .Shake:
    settings.shake = !settings.shake
  case .Language:
    count := len(shared.Language)
    next := int(settings.language) + (step if step != 0 else 1) + count
    settings.language = shared.Language(next % count)
  case .Up ..= .Say:
    menu.waiting = confirmed
  case .Reset_Controls:
    if confirmed {
      settings.keys = {}
      settings.buttons = {}
    }
  }
}

menu_draw :: proc(
  menu: ^Menu,
  input: ^shared.View_Input,
  console: ^Console,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[settings.language]
  title := texts[PAGE_TITLES[menu.page]]
  corner := console.glass.position
  draw_text(frame, title, corner, ACCENT)
  pointed, pointing := menu_row(menu, console)
  for index in 0 ..< item_count(menu.page) {
    item := item_at(menu.page, index)
    box := item_box(menu.page, console, index)
    selected := index == menu.item
    if selected || (pointing && index == pointed) {
      draw_box(frame, box.position, box.size, MARK_COLOR)
    }
    color := ACCENT if selected else LIGHT
    text := texts[item_text(item, input)]
    top := box.position.y + math.floor((box.size.y - GLYPH_EXTENT.y) / 2)
    draw_text(frame, text, {corner.x, top}, color)
    right := [2]f32{corner.x + GLASS_WIDTH, top}
    room := GLASS_WIDTH - text_width(text) - VALUE_GAP
    draw_value(item, selected && menu.waiting, right, room, color, input, settings, frame)
  }
}

@(private = "file")
item_text :: proc(item: Item, input: ^shared.View_Input) -> Text {
  if item == .Together && input.online.state == .Playing {
    return .Together_Leave
  }
  if item == .Join {
    #partial switch input.online.state {
    case .Joining:
      return .Joining
    case .Refused, .Lost:
      return REFUSED_TEXTS[input.online.refusal]
    }
  }
  return ITEM_TEXTS[item]
}

@(private)
text_end :: proc(text: string, room: f32) -> string {
  letters := max(int(room / GLYPH_EXTENT.x), 0)
  count := utf8.rune_count_in_string(text)
  return text if count <= letters else text[utf8.rune_offset(text, count - letters):]
}

@(private = "file")
draw_value :: proc(
  item: Item,
  waiting: bool,
  right: [2]f32,
  room: f32,
  color: shared.Color,
  input: ^shared.View_Input,
  settings: ^shared.Settings,
  frame: ^shared.Frame,
) {
  texts := &TEXTS[settings.language]
  #partial switch item {
  case .Master, .Effects, .Music, .Interface:
    volume := settings.volumes[shared.Volume(int(item) - int(Item.Master))]
    for step in 0 ..< shared.VOLUME_STEPS {
      left := right.x - f32(shared.VOLUME_STEPS - step) * VOLUME_STEP
      shade := color if step < volume else shared.Color{1, 1, 1, 0.2}
      draw_box(frame, {left, right.y}, {4, 7}, shade)
    }
  case .Full_Screen:
    draw_right(frame, texts[.On if settings.full_screen else .Off], right, color)
  case .Potato:
    draw_right(frame, texts[.On if settings.potato else .Off], right, color)
  case .Shake:
    draw_right(frame, texts[.On if settings.shake else .Off], right, color)
  case .Sliders, .Times, .Fps:
    draw_right(frame, texts[.On if overlay_of(item) in input.overlays else .Off], right, color)
  case .Language:
    draw_right(frame, texts[.Language_Name], right, color)
  case .Name, .Server:
    value := shared.text_of(&settings.name) if item == .Name else shared.text_of(&settings.server)
    if value == "" {
      draw_right(frame, texts[.Name_Hint], right, color)
    } else {
      draw_right(frame, text_end(value, room), right, color)
    }
  case .Character:
    draw_right(frame, texts[CHARACTER_TEXTS[game.Character(settings.character)]], right, color)
  case .Up ..= .Say:
    if waiting {
      draw_right(frame, texts[.Press_New], right, color)
    } else {
      prompt := &input.prompts[shared.Action(int(item) - int(Item.Up))]
      buffer: [2 * shared.PROMPT_LIMIT]u8
      name := prompt_fit(buffer[:], prompt, room - PROMPT_ROOM)
      draw_prompt(frame, name, {right.x - prompt_width(name), right.y - 1})
    }
  }
}

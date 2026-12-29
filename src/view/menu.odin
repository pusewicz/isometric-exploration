package view

import "core:math"

import "../shared"

@(private = "file")
TITLE_HEIGHT :: 12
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
  Main,
  Settings,
  Controls,
}

Menu :: struct {
  page:    Page,
  item:    int,
  waiting: bool,
}

@(private = "file")
Item :: enum {
  Continue,
  Settings,
  Controls,
  Quit,
  Master,
  Effects,
  Music,
  Interface,
  Full_Screen,
  Language,
  Up,
  Down,
  Left,
  Right,
  Primary,
  Menu,
  Center,
  Mood,
  Turn,
  Reload,
  End_Turn,
  Reset_Controls,
  Back,
}

#assert(int(Item.Full_Screen) - int(Item.Master) == len(shared.Volume))
#assert(int(Item.Reset_Controls) - int(Item.Up) == len(shared.Action))

@(private = "file", rodata)
PAGE_TITLES := [Page]Text {
  .Closed   = .Paused,
  .Main     = .Paused,
  .Settings = .Settings,
  .Controls = .Controls,
}

@(private = "file", rodata)
ITEM_TEXTS := [Item]Text {
  .Continue       = .Continue,
  .Settings       = .Settings,
  .Controls       = .Controls,
  .Quit           = .Quit,
  .Master         = .Volume_Master,
  .Effects        = .Volume_Effects,
  .Music          = .Volume_Music,
  .Interface      = .Volume_Interface,
  .Full_Screen    = .Full_Screen,
  .Language       = .Language,
  .Up             = .Action_Up,
  .Down           = .Action_Down,
  .Left           = .Action_Left,
  .Right          = .Action_Right,
  .Primary        = .Action_Primary,
  .Menu           = .Action_Menu,
  .Center         = .Action_Center,
  .Mood           = .Action_Mood,
  .Turn           = .Action_Turn,
  .Reload         = .Action_Reload,
  .End_Turn       = .Action_End_Turn,
  .Reset_Controls = .Reset_Controls,
  .Back           = .Back,
}

@(private = "file")
page_items :: proc(page: Page) -> (first, last: Item) {
  switch page {
  case .Closed, .Main:
    return .Continue, .Controls when ODIN_OS == .JS else .Quit
  case .Settings:
    return .Master, .Language
  case .Controls:
    return .Up, .Reset_Controls
  }
  return
}

@(private = "file")
item_count :: proc(page: Page) -> int {
  first, last := page_items(page)
  count := int(last) - int(first) + 1
  return count if page == .Main else count + 1
}

@(private = "file")
item_at :: proc(page: Page, index: int) -> Item {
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
  if menu.waiting {
    menu.waiting = !input.captured
  } else if menu.page == .Closed {
    if input.interrupted || .Menu in input.pressed {
      menu.page = .Main
      menu.item = 0
    }
  } else if .Menu in input.pressed {
    go_back(menu)
  } else {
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
  frame.paused = menu.page != .Closed
  if menu.waiting {
    first, _ := page_items(.Controls)
    frame.capture = shared.Action(int(item_at(.Controls, menu.item)) - int(first))
  }
  if !input.interrupted && (menu^ != before || settings^ != previous_settings) {
    shared.frame_sound(frame, int(Sound.Click), group = .Interface, gain = 0.3)
  }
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
  height := clamp(math.floor(room), GLASS_LINE, most)
  corner := console.glass.position + {-1, TITLE_HEIGHT + f32(index) * height}
  return {corner, {console.glass.size.x + 2, height}}
}

@(private = "file")
go_back :: proc(menu: ^Menu) {
  switch menu.page {
  case .Closed, .Main:
    menu^ = {}
  case .Settings:
    menu^ = {
      page = .Main,
      item = int(Item.Settings),
    }
  case .Controls:
    menu^ = {
      page = .Main,
      item = int(Item.Controls),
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
  case .Continue, .Back:
    if confirmed {
      go_back(menu)
    }
  case .Settings:
    if confirmed {
      menu^ = {
        page = .Settings,
      }
    }
  case .Controls:
    if confirmed {
      menu^ = {
        page = .Controls,
      }
    }
  case .Quit:
    frame.quit = confirmed
  case .Master, .Effects, .Music, .Interface:
    volume := &settings.volumes[shared.Volume(int(item) - int(Item.Master))]
    volume^ = clamp(volume^ + step, 0, shared.VOLUME_STEPS)
  case .Full_Screen:
    if !input.screen_fixed {
      settings.full_screen = !settings.full_screen
    }
  case .Language:
    count := len(shared.Language)
    next := int(settings.language) + (step if step != 0 else 1) + count
    settings.language = shared.Language(next % count)
  case .Up ..= .End_Turn:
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
    text := texts[ITEM_TEXTS[item]]
    top := box.position.y + math.floor((box.size.y - GLYPH_EXTENT.y) / 2)
    draw_text(frame, text, {corner.x, top}, color)
    right := [2]f32{corner.x + GLASS_WIDTH, top}
    room := GLASS_WIDTH - text_width(text) - VALUE_GAP
    draw_value(item, selected && menu.waiting, right, room, color, input, settings, frame)
  }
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
  case .Language:
    draw_right(frame, texts[.Language_Name], right, color)
  case .Up ..= .End_Turn:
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

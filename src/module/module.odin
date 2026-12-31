package module

import "base:runtime"
import "core:slice"

import "../game"
import "../shared"
import "../view"

@(export)
module_layout :: proc() -> u64 {
  return shared.api_layout()
}

@(private = "file")
sound_names :: proc() -> []string {
  info := runtime.type_info_base(type_info_of(view.Sound))
  return info.variant.(^runtime.Type_Info_Enum).names
}

@(export)
module_api :: proc() -> shared.Api {
  return {
    assets = {
      picture = {atlas = view.ATLAS, fire = view.FIRE, scenes = view.scene_assets()},
      sounds = slice.enumerated_array(&view.SOUNDS),
      names = sound_names(),
    },
    game = {
      size = size_of(game.State),
      align = align_of(game.State),
      layout = shared.layout_hash(game.State),
    },
    view = {
      size = size_of(view.State),
      align = align_of(view.State),
      layout = shared.layout_hash(view.State),
    },
    save = {
      version = game.SAVE_VERSION,
      size = size_of(game.Save),
      layout = shared.layout_hash(game.Save),
    },
    game_init = proc(rules: rawptr, seed: u64) {
      game.state_init((^game.State)(rules), seed)
    },
    game_step = proc(rules: rawptr, input: shared.Input) {
      game.state_step((^game.State)(rules), input)
    },
    game_bot = proc(rules: rawptr) -> shared.Input {
      return game.bot_input((^game.State)(rules))
    },
    game_status = proc(rules: rawptr) -> shared.Status {
      state := (^game.State)(rules)
      return {
        seed = state.seed,
        tick = state.tick,
        hash = game.state_hash(state),
        valid = game.state_is_valid(state),
        bot_finished = game.bot_finished(state),
        save_revision = state.save_revision,
      }
    },
    game_save = proc(rules: rawptr, data: []u8) {
      game.save_write((^game.State)(rules), data)
    },
    game_load = proc(rules: rawptr, version: u32, data: []u8) -> bool {
      return game.save_read((^game.State)(rules), version, data)
    },
    game_join = proc(rules: rawptr, name: string, character: int) {
      game.online_join((^game.State)(rules), name, u32(character))
    },
    game_online = proc(rules: rawptr) -> shared.Online_Status {
      return (^game.State)(rules).online.status
    },
    game_send = proc(rules: rawptr, data: []u8) -> []u8 {
      return game.online_send((^game.State)(rules), data)
    },
    game_take = proc(rules: rawptr, data: []u8) -> bool {
      return game.online_receive((^game.State)(rules), data)
    },
    game_say = proc(rules: rawptr, text: string) -> bool {
      return game.online_say((^game.State)(rules), text)
    },
    view_init = proc(state, rules: rawptr) {
      view.state_init((^view.State)(state), (^game.State)(rules))
    },
    view_update = proc(
      state, rules: rawptr,
      input: shared.View_Input,
      settings: ^shared.Settings,
      frame: ^shared.Frame,
    ) {
      view.state_update((^view.State)(state), (^game.State)(rules), input, settings, frame)
    },
  }
}

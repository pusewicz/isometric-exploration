package view

import "../game"
import "../shared"

LINE_TICKS :: 3 * shared.TICKS_PER_SECOND
TALK_FIRST_TICKS :: 7 * shared.TICKS_PER_SECOND
@(private = "file")
PAUSE_TICKS :: 14 * shared.TICKS_PER_SECOND
@(private = "file")
PAUSE_JITTER_TICKS :: 12 * shared.TICKS_PER_SECOND
@(private = "file")
TOGETHER_TICKS :: MOST_LINES * LINE_TICKS + PAUSE_TICKS + PAUSE_JITTER_TICKS
@(private = "file")
TALK_SALT :: 611
@(private = "file")
MOST_LINES :: 3

Script :: enum u8 {
  None,
  Sea,
  Pump,
  Nets,
  Lights,
  Grave,
  Barrel,
  Raid_Tinker,
  Raid_Keeper,
  Win_Tinker,
  Win_Keeper,
}

Line :: struct {
  who:  game.Actor_Id,
  text: Text,
}

Script_Lines :: struct {
  count: int,
  lines: [MOST_LINES]Line,
}

@(rodata)
SCRIPTS := [Script]Script_Lines {
  .None        = {},
  .Sea         = {3, {{.Tinker, .Talk_Sea_1}, {.Keeper, .Talk_Sea_2}, {.Tinker, .Talk_Sea_3}}},
  .Pump        = {3, {{.Keeper, .Talk_Pump_1}, {.Tinker, .Talk_Pump_2}, {.Keeper, .Talk_Pump_3}}},
  .Nets        = {3, {{.Tinker, .Talk_Nets_1}, {.Keeper, .Talk_Nets_2}, {.Tinker, .Talk_Nets_3}}},
  .Lights      = {
    3,
    {{.Keeper, .Talk_Lights_1}, {.Tinker, .Talk_Lights_2}, {.Keeper, .Talk_Lights_3}},
  },
  .Grave       = {
    3,
    {{.Keeper, .Talk_Grave_1}, {.Tinker, .Talk_Grave_2}, {.Keeper, .Talk_Grave_3}},
  },
  .Barrel      = {
    3,
    {{.Tinker, .Talk_Barrel_1}, {.Keeper, .Talk_Barrel_2}, {.Tinker, .Talk_Barrel_3}},
  },
  .Raid_Tinker = {2, {0 = {.Tinker, .Talk_Raid_Tinker}, 1 = {.Raider, .Talk_Raid_Raider}}},
  .Raid_Keeper = {2, {0 = {.Keeper, .Talk_Raid_Keeper}, 1 = {.Raider, .Talk_Raid_Raider}}},
  .Win_Tinker  = {2, {0 = {.Drifter, .Talk_Win_Drifter}, 1 = {.Tinker, .Talk_Win_Tinker}}},
  .Win_Keeper  = {2, {0 = {.Drifter, .Talk_Win_Drifter}, 1 = {.Keeper, .Talk_Win_Keeper}}},
}

@(private = "file", rodata)
GOSSIP_BEFORE := [?]Script{.Sea, .Lights, .Pump, .Nets}
@(private = "file", rodata)
GOSSIP_AFTER := [?]Script{.Barrel, .Grave, .Sea, .Pump, .Nets}

@(private = "file", rodata)
VOICE_COLORS := #partial [game.Actor_Id]shared.Color {
  .Drifter = LIGHT,
  .Tinker  = {0.62, 0.88, 0.80, 1},
  .Keeper  = {0.96, 0.86, 0.62, 1},
  .Raider  = {0.98, 0.62, 0.50, 1},
}

Talk :: struct {
  script: Script,
  start:  u64,
  next:   u64,
  told:   int,
}

@(private)
talk_update :: proc(state: ^State, rules: ^game.State) {
  talk := &state.talk
  if rules.tick < talk.start {
    talk^ = {}
  }
  if rules.pinned || rules.fight.phase == .Lost {
    talk.script = .None
    return
  }
  if rules.online.role == .Client {
    talk_together(talk, rules)
    return
  }
  near_tinker := nearest_villager(rules) == .Tinker
  if rules.fight.phase == .Fighting && state.phase == .Quiet {
    talk_start(talk, rules, .Raid_Tinker if near_tinker else .Raid_Keeper)
    return
  }
  if rules.fight.wins > state.wins {
    talk.told = 0
    talk_start(talk, rules, .Win_Tinker if near_tinker else .Win_Keeper)
    return
  }
  if talk.script != .None {
    end := talk.start + u64(SCRIPTS[talk.script].count * LINE_TICKS)
    if rules.tick < end {
      return
    }
    talk.script = .None
    talk.next = end + PAUSE_TICKS + u64(random(talk.told, TALK_SALT) * PAUSE_JITTER_TICKS)
  }
  if rules.fight.phase != .Quiet || rules.tick < max(talk.next, TALK_FIRST_TICKS) {
    return
  }
  for id in ([?]game.Actor_Id{.Tinker, .Keeper}) {
    if !game.is_near_camera(rules, rules.actors[id].hex) {
      return
    }
  }
  choices := GOSSIP_BEFORE[:] if rules.fight.wins == 0 else GOSSIP_AFTER[:]
  talk_start(talk, rules, choices[talk.told % len(choices)])
  talk.told += 1
}

@(private = "file")
talk_together :: proc(talk: ^Talk, rules: ^game.State) {
  turn := rules.tick / TOGETHER_TICKS
  choice := int(turn % len(GOSSIP_BEFORE))
  start :=
    turn * TOGETHER_TICKS + u64(random(int(turn % TIME_WRAP), TALK_SALT) * PAUSE_JITTER_TICKS)
  if !rules.online.shown || rules.tick < start {
    talk.script = .None
    return
  }
  talk.script = GOSSIP_BEFORE[choice]
  talk.start = start
}

@(private)
talk_line :: proc(talk: ^Talk, rules: ^game.State) -> (line: Line, ok: bool) {
  script := &SCRIPTS[talk.script]
  index := int((rules.tick - talk.start) / LINE_TICKS)
  if index >= script.count {
    return {}, false
  }
  line = script.lines[index]
  return line, rules.actors[line.who].activity not_in game.OUT_OF_PLAY
}

@(private)
talk_draw :: proc(
  talk: ^Talk,
  rules: ^game.State,
  eye: ^Eye,
  areas: ^Areas,
  language: shared.Language,
  frame: ^shared.Frame,
) {
  line, ok := talk_line(talk, rules)
  if !ok || eye.bent || !game.is_near_camera(rules, rules.actors[line.who].hex) {
    return
  }
  head := head_of(rules, eye, line.who)
  text := TEXTS[language][line.text]
  label_draw(frame, areas, head, text, VOICE_COLORS[line.who], side = .Above)
}

@(private = "file")
talk_start :: proc(talk: ^Talk, rules: ^game.State, script: Script) {
  talk.script = script
  talk.start = rules.tick
}

@(private = "file")
nearest_villager :: proc(rules: ^game.State) -> game.Actor_Id {
  player := rules.actors[game.PLAYER].hex
  tinker := game.hex_distance(player, rules.actors[.Tinker].hex)
  keeper := game.hex_distance(player, rules.actors[.Keeper].hex)
  return .Tinker if tinker <= keeper else .Keeper
}

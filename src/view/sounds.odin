package view

import "core:math"

import "../game"
import "../shared"

@(private = "file")
MAX_GUEST_STEPS :: 8
@(private = "file")
STEP_GAIN :: 0.35
@(private = "file")
RUN_STEP_GAIN :: 0.5

Sound :: enum {
  Click,
  Step_Left,
  Step_Right,
  Flare,
  Pump,
  Hammer,
  Switch,
  Bell,
  Wind,
  Fire,
  Shot,
  Reload,
  Hit,
  Fall,
  Rain,
  Downpour,
  Rain_Metal,
  Thunder,
  Thunder_Far,
  Music,
  Cat_Meow,
  Cat_Purr,
  Radio_Static,
  Radio_Voice,
  Radio_Tune,
  Hum,
  Alarm,
  Battle,
  Ghost_Laugh,
  Siren,
  Motor,
  Clank,
  Grind,
  Slam,
  Knock,
  Door_Sea,
  Boom,
  Thud,
  Finish,
  Whiz,
  Ricochet,
  Casing,
  Heart,
  Empty,
  Turn,
}

when ODIN_OS == .JS {
  @(rodata)
  SOUNDS: [Sound][]u8
} else {
  @(rodata)
  SOUNDS := [Sound][]u8 {
    .Click        = #load("../../assets/sounds/click.wav"),
    .Step_Left    = #load("../../assets/sounds/step_left.wav"),
    .Step_Right   = #load("../../assets/sounds/step_right.wav"),
    .Flare        = #load("../../assets/sounds/flare.wav"),
    .Pump         = #load("../../assets/sounds/pump.wav"),
    .Hammer       = #load("../../assets/sounds/hammer.wav"),
    .Switch       = #load("../../assets/sounds/switch.wav"),
    .Bell         = #load("../../assets/sounds/bell.wav"),
    .Wind         = #load("../../assets/sounds/wind.wav"),
    .Fire         = #load("../../assets/sounds/fire.wav"),
    .Shot         = #load("../../assets/sounds/shot.wav"),
    .Reload       = #load("../../assets/sounds/reload.wav"),
    .Hit          = #load("../../assets/sounds/hit.wav"),
    .Fall         = #load("../../assets/sounds/fall.wav"),
    .Rain         = #load("../../assets/sounds/rain.wav"),
    .Downpour     = #load("../../assets/sounds/downpour.wav"),
    .Rain_Metal   = #load("../../assets/sounds/rain_metal.wav"),
    .Thunder      = #load("../../assets/sounds/thunder.wav"),
    .Thunder_Far  = #load("../../assets/sounds/thunder_far.wav"),
    .Music        = #load("../../assets/sounds/music.flac"),
    .Cat_Meow     = #load("../../assets/sounds/cat_meow.wav"),
    .Cat_Purr     = #load("../../assets/sounds/cat_purr.wav"),
    .Radio_Static = #load("../../assets/sounds/radio_static.wav"),
    .Radio_Voice  = #load("../../assets/sounds/radio_voice.wav"),
    .Radio_Tune   = #load("../../assets/sounds/radio_tune.wav"),
    .Hum          = #load("../../assets/sounds/hum.wav"),
    .Alarm        = #load("../../assets/sounds/alarm.wav"),
    .Battle       = #load("../../assets/sounds/battle.flac"),
    .Ghost_Laugh  = #load("../../assets/sounds/ghost_laugh.wav"),
    .Siren        = #load("../../assets/sounds/siren.wav"),
    .Motor        = #load("../../assets/sounds/motor.wav"),
    .Clank        = #load("../../assets/sounds/clank.wav"),
    .Grind        = #load("../../assets/sounds/grind.wav"),
    .Slam         = #load("../../assets/sounds/slam.wav"),
    .Knock        = #load("../../assets/sounds/knock.wav"),
    .Door_Sea     = #load("../../assets/sounds/door_sea.wav"),
    .Boom         = #load("../../assets/sounds/boom.wav"),
    .Thud         = #load("../../assets/sounds/thud.wav"),
    .Finish       = #load("../../assets/sounds/finish.wav"),
    .Whiz         = #load("../../assets/sounds/whiz.wav"),
    .Ricochet     = #load("../../assets/sounds/ricochet.wav"),
    .Casing       = #load("../../assets/sounds/casing.wav"),
    .Heart        = #load("../../assets/sounds/heart.wav"),
    .Empty        = #load("../../assets/sounds/empty.wav"),
    .Turn         = #load("../../assets/sounds/turn.wav"),
  }
}

@(private = "file", rodata)
SPOT_SOUNDS := [game.Spot_Kind]Sound {
  .Brazier = .Flare,
  .Pump    = .Pump,
  .Bench   = .Hammer,
  .Lamp    = .Switch,
  .Bell    = .Bell,
  .Radio   = .Switch,
  .Door    = .Switch,
}

@(private = "file")
HEARING :: 15
@(private = "file")
WIDTH :: 12
@(private = "file")
SHOT_LEAST_GAIN :: 0.35
@(private = "file")
SHOT_SALT :: 5501
@(private = "file", rodata)
STATION_SOUNDS := [game.Station]Maybe(Sound) {
  .Off    = nil,
  .Static = .Radio_Static,
  .Voice  = .Radio_Voice,
  .Tune   = .Radio_Tune,
}

@(private = "file")
RADIO_LOOP :: 6
@(private = "file")
HUM_LOOP :: RADIO_LOOP + len(game.Station)
@(private = "file")
BATTLE_LOOP :: HUM_LOOP + 1
@(private = "file")
BUNKER_LOOP :: BATTLE_LOOP + 1
@(private = "file")
THUNDER_NEAR :: 0.35
@(private = "file")
LANDING_UNITS :: game.FALL_UNITS * 5 / 8

@(private)
sounds_update :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  wind := 0.32 + 0.128 * rules.sky.wind
  shared.frame_loop(frame, 0, int(Sound.Wind), group = .Effects, gain = wind)
  weather_sounds(state, rules, frame)
  gain, pan := hear(rules, game.hex_place(game.LEVEL_SPOTS[.Brazier].at))
  shared.frame_loop(frame, 1, int(Sound.Fire), group = .Effects, gain = gain * 0.6, pan = pan)
  battle := score_sounds(state, rules, frame)
  gain, pan = hear(rules, game.hex_place(game.LEVEL_HAND))
  if gain > 0 {
    shared.frame_loop(
      frame,
      HUM_LOOP,
      int(Sound.Hum),
      group = .Effects,
      gain = gain * 0.7,
      pan = pan,
    )
  }
  if rules.changes != state.changes || rules.orders != state.orders {
    shared.frame_sound(frame, int(Sound.Click), group = .Interface, gain = 0.25)
  }
  for sound, spot in SPOT_SOUNDS {
    if rules.uses[spot] != state.uses[spot] {
      gain, pan = hear(rules, game.hex_place(game.LEVEL_SPOTS[spot].at))
      shared.frame_sound(frame, int(sound), gain = gain * 0.8, pan = pan)
    }
  }
  fight_sounds(state, rules, frame)
  radio_sounds(rules, frame, battle)
  cat_sounds(state, rules, frame)
  ghost_sounds(state, rules, frame)
  bunker_sounds(state, rules, frame, BUNKER_LOOP)
  dialog_sounds(state, rules, frame)
  guest_steps := 0
  for index in 0 ..< game.actor_count(rules) {
    id := game.Actor_Id(index)
    actor := game.actor_at(rules, id)
    if half, landed := foot_landed(state, actor, id); landed {
      gain, pan = hear(rules, game.actor_place(actor))
      if game.is_guest(id) {
        if gain == 0 || guest_steps == MAX_GUEST_STEPS {
          continue
        }
        guest_steps += 1
      }
      step := Sound.Step_Left if half == 0 else Sound.Step_Right
      loud: f32 = RUN_STEP_GAIN if actor.activity == .Run else STEP_GAIN
      shared.frame_sound(frame, int(step), gain = gain * loud, pan = pan)
    }
  }
}

@(private = "file")
score_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) -> (battle: f32) {
  score_step(&state.score, rules)
  battle = state.score.battle
  duck := feel_duck(&state.feel)
  shared.frame_loop(frame, 5, int(Sound.Music), gain = CALM_GAIN * (1 - battle) * duck)
  if battle > 0 {
    shared.frame_loop(frame, BATTLE_LOOP, int(Sound.Battle), gain = BATTLE_GAIN * battle * duck)
  }
  if rules.fight.phase == .Fighting && state.phase == .Quiet {
    shared.frame_sound(frame, int(Sound.Alarm), group = .Music, gain = ALARM_GAIN)
  }
  return battle
}

@(private = "file")
radio_sounds :: proc(rules: ^game.State, frame: ^shared.Frame, battle: f32) {
  sound, on := STATION_SOUNDS[rules.station].?
  if !on {
    return
  }
  gain, pan := hear(rules, game.hex_place(game.LEVEL_SPOTS[.Radio].at))
  handle := RADIO_LOOP + int(rules.station)
  gain *= 0.4 * (1 - battle)
  shared.frame_loop(frame, handle, int(sound), group = .Effects, gain = gain, pan = pan)
}

@(private = "file")
cat_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  cat := &rules.actors[.Cat]
  gain, pan := hear(rules, game.actor_place(cat))
  if rules.cat.pets > state.pets {
    shared.frame_sound(frame, int(Sound.Cat_Meow), gain = gain * 0.6, pan = pan)
    shared.frame_sound(frame, int(Sound.Cat_Purr), gain = gain * 0.7, pan = pan)
  } else if state.asleep && cat.activity != .Sleep {
    shared.frame_sound(frame, int(Sound.Cat_Meow), gain = gain * 0.25, pan = pan, pitch = 1.1)
  }
}

@(private = "file")
weather_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  sky := &rules.sky
  if sky.rain > 0 {
    heavy := math.smoothstep(f32(0.4), 1, sky.rain)
    light := math.smoothstep(f32(0), 0.5, sky.rain) * (1 - 0.6 * heavy)
    near, pan := hear(rules, game.hex_place(game.LEVEL_SPOTS[.Lamp].at))
    shared.frame_loop(frame, 2, int(Sound.Rain), group = .Effects, gain = light * 0.45)
    shared.frame_loop(frame, 3, int(Sound.Downpour), group = .Effects, gain = heavy * 0.4)
    metal := near * math.sqrt(sky.rain) * 0.6
    shared.frame_loop(frame, 4, int(Sound.Rain_Metal), group = .Effects, gain = metal, pan = pan)
  }
  if heard := thunders(rules); heard > state.thunders {
    away := sky.strike.away
    sound := Sound.Thunder if away < THUNDER_NEAR else Sound.Thunder_Far
    shared.frame_sound(
      frame,
      int(sound),
      gain = math.lerp(f32(1), 0.75, away),
      pan = sky.strike.side * 0.5,
      pitch = math.lerp(f32(1.05), 0.85, away),
    )
  }
}

@(private = "file")
fight_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  fight := &rules.fight
  if fight.shots != state.shots {
    shot_sounds(rules, frame)
  }
  casing_sounds(state, rules, frame)
  if heart_beats(rules, state.seen) {
    shared.frame_sound(frame, int(Sound.Heart), gain = 0.9)
  }
  if fight.phase == .Fighting && fight.turn == game.PLAYER && state.feel.turn != game.PLAYER {
    shared.frame_sound(frame, int(Sound.Turn), group = .Interface, gain = 0.5)
  }
  if fight.reloads != state.reloads {
    gain, pan := hear(rules, game.actor_place(&rules.actors[fight.turn]))
    shared.frame_sound(frame, int(Sound.Reload), gain = gain * 0.6, pan = pan)
  }
  for id in fallen(rules) - state.fallen {
    gain, pan := hear(rules, game.actor_place(&rules.actors[id]))
    shared.frame_sound(frame, int(Sound.Fall), gain = gain * 0.8, pan = pan)
  }
}

@(private = "file")
shot_sounds :: proc(rules: ^game.State, frame: ^shared.Frame) {
  fight := &rules.fight
  shot := &fight.shot
  gain, pan := hear(rules, game.hex_place(shot.from))
  gain = max(gain, SHOT_LEAST_GAIN)
  pitch := 0.94 + 0.12 * random(fight.shots, SHOT_SALT)
  shared.frame_sound(frame, int(Sound.Shot), gain = gain, pan = pan, pitch = pitch)
  shared.frame_sound(frame, int(Sound.Boom), gain = gain, pan = pan * 0.5, pitch = pitch)
  impact := impact_of(shot, fight.shots)
  gain, pan = hear(rules, impact.at.xz)
  gain = max(gain, SHOT_LEAST_GAIN)
  if shot.hit {
    shared.frame_sound(frame, int(Sound.Hit), gain = gain * 0.7, pan = pan, pitch = pitch)
    shared.frame_sound(frame, int(Sound.Thud), gain = gain, pan = pan, pitch = 2 - pitch)
    if shot_kills(rules) {
      shared.frame_sound(frame, int(Sound.Finish), group = .Music, gain = 0.8)
    }
    return
  }
  if shot.shooter != game.PLAYER {
    shared.frame_sound(frame, int(Sound.Whiz), gain = 0.7, pan = -pan, pitch = pitch)
  }
  if impact.kind != .Ground {
    shared.frame_sound(frame, int(Sound.Ricochet), gain = gain * 0.6, pan = pan, pitch = pitch)
  }
}

@(private = "file")
casing_sounds :: proc(state: ^State, rules: ^game.State, frame: ^shared.Frame) {
  for &casing in state.feel.casings {
    lands := casing_lands(&casing)
    if casing.seed > 0 && state.seen < lands && rules.tick >= lands {
      gain, pan := hear(rules, casing.at)
      pitch := 0.9 + 0.25 * random(casing.seed, SHOT_SALT)
      shared.frame_sound(frame, int(Sound.Casing), gain = gain * 0.5, pan = pan, pitch = pitch)
    }
  }
}

@(private)
fallen :: proc(rules: ^game.State) -> (ids: bit_set[game.Actor_Id;u16]) {
  for &actor, id in rules.actors {
    if actor.activity == .Down || (actor.activity == .Fall && actor.units >= LANDING_UNITS) {
      ids += {id}
    }
  }
  return ids
}

@(private)
hear :: proc(rules: ^game.State, place: [2]f32) -> (gain, pan: f32) {
  offset := place - rules.camera.value
  away := math.sqrt(offset.x * offset.x + offset.y * offset.y)
  near := clamp(1 - away / HEARING, 0, 1)
  return near * near, clamp(offset.x / WIDTH, -0.9, 0.9)
}

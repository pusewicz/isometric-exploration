#+build !js
#+build !freestanding
package view

import "core:fmt"
import "core:testing"

import "../../build/atlas"
import "../game"
import "../shared"

@(private = "file")
LAYOUT :: shared.Picture_Layout{{1280, 720}, {640, 360}, 2, {1280, 720}}

@(private = "file")
point_at :: proc(fixture: ^Fixture, canvas: [2]f32, clicked := false) -> shared.View_Input {
  return {
    seconds = 1.0 / 60,
    pointer = {position = canvas * f32(LAYOUT.scale), inside = true, clicked = clicked},
  }
}

@(private = "file")
eye_of :: proc(fixture: ^Fixture) -> Eye {
  return eye_take(&fixture.rules, 0, shared.layout_with_console(LAYOUT))
}

@(private)
shows :: proc(frame: ^shared.Frame, text: string) -> bool {
  wanted := new(shared.Frame, context.temp_allocator)
  draw_text(wanted, text, {}, LIGHT)
  letters := wanted.sprites[len(wanted.sprites) / 2:]
  start: for index in 0 ..= len(frame.sprites) - len(letters) {
    origin := frame.sprites[index].position
    for letter, offset in letters {
      sprite := frame.sprites[index + offset]
      if sprite.source != letter.source || sprite.position - origin != letter.position {
        continue start
      }
    }
    return true
  }
  return false
}

@(test)
a_fight_fits_the_picture_with_the_pointer_everywhere :: proc(t: ^testing.T) {
  atlas := atlas_size(t)
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules := &fixture.rules
  for language in shared.Language {
    fixture.settings.language = language
    for layout in each_layout() {
      for case_index in 0 ..< 8 {
        rules.panel = case_index & 1 != 0
        rules.fight.shots = case_index >> 1 & 1
        rules.fight.shot = {
          shooter = .Raider if case_index & 4 != 0 else game.PLAYER,
          hit     = true,
          damage  = 10,
          tick    = rules.tick - 30,
        }
        for column in 0 ..= 16 {
          for row in 0 ..= 9 {
            part := [2]f32{f32(column) / 16, f32(row) / 9}
            size := [2]f32{f32(layout.pixels.x), f32(layout.pixels.y)}
            input := shared.View_Input {
              prompts = longest_prompts(),
              pointer = {position = part * (size - 2) + 1, inside = true},
            }
            fixture_update(fixture, input, layout, staged = false)
            fault := layout_fault(&fixture.frame.picture, atlas)
            if !testing.expectf(t, fault == "", "%v %v %v: %s", language, layout, part, fault) {
              return
            }
          }
        }
      }
    }
  }
}

@(test)
the_pointer_shows_the_chance_and_the_cost_of_the_rules :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules := &fixture.rules
  frame := &fixture.frame
  fixture_update(fixture, layout = LAYOUT, staged = false)
  chance := game.hit_chance(rules.actors[game.PLAYER].hex, rules.actors[.Raider].hex)
  testing.expect(t, shows(frame, fmt.tprintf("%d%%", chance)))
  testing.expect(t, shows(frame, "Your turn"))

  hex := game.Hex{33, 46}
  place := game.hex_place(hex)
  eye := eye_of(fixture)
  cost, ok := game.fight_walk_cost(rules, game.PLAYER, hex)
  testing.expect(t, ok)
  ground := eye_canvas(&eye, {place.x, 0, place.y})
  fixture_update(fixture, point_at(fixture, ground), LAYOUT, staged = false)
  testing.expect(t, shows(frame, fmt.tprintf("Cost %d", cost)))

  for turn in ([?]shared.Turn{{}, {yaw = 0.8, tilt = 0.2, zoom = 0.3}}) {
    rules.turn, rules.turn_previous = turn, turn
    eye = eye_of(fixture)
    at := game.hex_place(rules.actors[.Raider].hex)
    for height in ([?]f32{0.1, 1.1, 2.0}) {
      chest := eye_canvas(&eye, {at.x, height, at.y})
      fixture_update(fixture, point_at(fixture, chest, true), LAYOUT)
      testing.expect(t, shows(frame, fmt.tprintf("%d%%, cost %d", chance, game.SHOT_COST)))
      testing.expect_value(t, frame.order, game.order_of(rules.actors[.Raider].hex))
    }
  }
}

@(test)
the_display_tells_why_an_action_is_not_possible :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules := &fixture.rules
  eye := eye_of(fixture)
  at := game.hex_place(rules.actors[.Raider].hex)
  input := point_at(fixture, eye_canvas(&eye, {at.x, 1, at.y}))
  rules.actors[game.PLAYER].shells = 0
  fixture_update(fixture, input, LAYOUT, staged = false)
  testing.expect(t, shows(&fixture.frame, "Reload first"))
  rules.actors[game.PLAYER].shells = 1
  rules.fight.points = game.SHOT_COST - 1
  fixture_update(fixture, input, LAYOUT, staged = false)
  testing.expect(t, shows(&fixture.frame, "Too few points"))
}

@(test)
the_interface_stops_a_click :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  for place in ([?][2]f32{{481, 2}, {560, 170}, {638, 358}}) {
    fixture_update(fixture, point_at(fixture, place, true), LAYOUT)
    testing.expect_value(t, fixture.frame.order, shared.NO_ORDER)
  }
  fixture_update(fixture, point_at(fixture, {240, 180}, true), LAYOUT)
  testing.expect(t, fixture.frame.order != shared.NO_ORDER)
}

@(test)
the_turn_shows_only_in_a_fight :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture, staged = false)
  testing.expect(t, !shows(&fixture.frame, "Your turn"))
  fixture_fight(fixture)
  fixture_update(fixture, staged = false)
  testing.expect(t, shows(&fixture.frame, "Your turn"))
}

@(test)
the_picture_fades_out_after_a_defeat_and_in_again :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules := &fixture.rules
  rules.actors[game.PLAYER].activity = .Down
  game.state_step(rules, {})
  testing.expect_value(t, rules.fight.phase, game.Fight_Phase.Lost)
  previous := f32(1)
  darkest := f32(1)
  for rules.fight.phase == .Lost {
    fixture_update(fixture, staged = false)
    fade := fixture.frame.stage.fade
    testing.expect(t, fade <= previous)
    previous = fade
    darkest = min(darkest, fade)
    game.state_step(rules, {})
  }
  testing.expect_value(t, darkest, 0)
  for _ in 0 ..< shared.TICKS_PER_SECOND {
    game.state_step(rules, {})
  }
  fixture_update(fixture, staged = false)
  testing.expect_value(t, fixture.frame.stage.fade, 1)
}

@(test)
the_console_has_room_for_its_texts :: proc(t: ^testing.T) {
  for texts, language in TEXTS {
    for id in REFUSAL_TEXTS {
      testing.expectf(t, text_width(texts[id]) <= GLASS_WIDTH, "%v %v", language, id)
    }
    for id in ([?]Text{.Raider_Turn, .You_Fell, .Paused, .Settings, .Controls}) {
      testing.expectf(t, text_width(texts[id]) <= GLASS_WIDTH, "%v %v", language, id)
    }
    BUTTONS :: [?]Text {
      .Action_Reload,
      .Action_End_Turn,
      .Action_Center,
      .Action_Turn,
      .Action_Primary,
      .Action_Menu,
    }
    for id in BUTTONS {
      width := text_width(texts[id])
      testing.expectf(t, width <= atlas.BUTTON_UP.size.x - 8, "%v %v", language, id)
    }
    testing.expectf(t, text_width(texts[.Health]) <= 40, "%v", language)
    for id in ([?]Text{.Points, .Shells}) {
      testing.expectf(t, text_width(texts[id]) <= 68, "%v %v", language, id)
    }
  }
}

@(private)
shoot_at_raider :: proc(fixture: ^Fixture) {
  rules := &fixture.rules
  shots := rules.fight.shots
  game.state_step(rules, {order = game.order_of(rules.actors[.Raider].hex)})
  for rules.fight.shots == shots {
    fixture_update(fixture)
    game.state_step(rules, {})
  }
}

@(private)
count_sound :: proc(frame: ^shared.Frame, wanted: Sound) -> int {
  count := 0
  for sound in frame.sounds {
    count += int(sound.sound == int(wanted))
  }
  return count
}

@(test)
a_shot_gives_one_sound_a_flash_and_smoke_that_ends :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  fixture_update(fixture)
  lights := len(fixture.frame.stage.lights)
  shoot_at_raider(fixture)
  fixture_update(fixture)
  testing.expect_value(t, count_sound(&fixture.frame, .Shot), 1)
  testing.expect_value(t, count_sound(&fixture.frame, .Hit), int(fixture.rules.fight.shot.hit))
  testing.expect_value(t, len(fixture.frame.stage.lights), lights + 1)
  puffs :: proc(frame: ^shared.Frame) -> (count: int) {
    for instance in frame.stage.instances {
      count += int(instance.id == PUFF_ID)
    }
    return count
  }
  testing.expect(t, puffs(&fixture.frame) > 0)
  fixture_update(fixture)
  testing.expect_value(t, count_sound(&fixture.frame, .Shot), 0)
  fixture.rules.tick += shared.TICKS_PER_SECOND / 2
  fixture_update(fixture)
  testing.expect_value(t, len(fixture.frame.stage.lights), lights)
  testing.expect(t, puffs(&fixture.frame) > 0)
  fixture.rules.tick += 3 * shared.TICKS_PER_SECOND
  fixture_update(fixture)
  testing.expect_value(t, puffs(&fixture.frame), 0)
}

@(test)
a_reload_and_a_fall_give_one_sound_each :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_fight(fixture)
  rules := &fixture.rules
  fixture_update(fixture)
  rules.actors[game.PLAYER].shells = 0
  reloads, falls := 0, 0
  game.state_step(rules, {pressed = {.Reload}})
  for tick in 0 ..< 4 * shared.TICKS_PER_SECOND {
    if tick == 2 * shared.TICKS_PER_SECOND {
      rules.actors[.Raider].activity = .Fall
      rules.actors[.Raider].units = 0
    }
    fixture_update(fixture)
    reloads += count_sound(&fixture.frame, .Reload)
    falls += count_sound(&fixture.frame, .Fall)
    game.state_step(rules, {})
  }
  testing.expect_value(t, reloads, 1)
  testing.expect_value(t, falls, 1)
}

@(test)
only_music_uses_the_music_volume_and_each_loop_has_its_handle :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture.rules.sky.rain = 1
  for fighting in ([2]bool{false, true}) {
    if fighting {
      fixture_fight(fixture)
    }
    fixture_update(fixture, staged = false)
    count := 0
    handles: bit_set[0 ..< 32]
    for loop in fixture.frame.loops {
      testing.expectf(t, loop.handle not_in handles, "Two loops have the handle %d", loop.handle)
      handles += {loop.handle}
      is_music := Sound(loop.sound) == .Music || Sound(loop.sound) == .Battle
      testing.expect_value(t, loop.group == .Music, is_music)
      count += int(is_music)
    }
    testing.expect_value(t, count, 2 if fighting else 1)
  }
}

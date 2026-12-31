#+build !js
#+build !freestanding
package view

import "core:strings"
import "core:testing"

import "../game"
import "../shared"

@(private = "file")
clicks :: proc(fixture: ^Fixture) -> (count: int) {
  for sound in fixture.frame.sounds {
    count += int(sound.sound == int(Sound.Click))
  }
  return count
}

@(test)
one_change_makes_one_click :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 0)
  game.state_step(&fixture.rules, {pressed = {.Time}})
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 1)
  fixture_update(fixture)
  testing.expect_value(t, clicks(fixture), 0)
}

@(test)
a_click_orders_the_hexagon_under_the_pointer :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for output in ([][2]int{{640, 360}, {1280, 720}, {2560, 1440}, {1512, 982}}) {
    for resolution in shared.Resolution {
      fixture.rules.resolution = resolution
      layout := shared.picture_layout(output, .Window)
      grid := shared.stage_grid(shared.layout_with_console(layout).world, resolution)
      fixture_update(fixture, layout = layout)
      center := fixture.frame.stage.center
      middle := game.hex_from_place(center)
      for offset in ([][2]int{{0, 0}, {-4, -3}, {5, 2}, {3, -4}}) {
        hex := game.Hex{middle.column + i16(offset.x), middle.row + i16(offset.y)}
        place := game.hex_place(hex)
        pixel := shared.world_to_grid(grid, center, {place.x, 0, place.y}) * f32(grid.step)
        input := shared.View_Input {
          seconds = 1.0 / 60,
          pointer = {position = pixel, inside = true, clicked = true},
        }
        fixture_update(fixture, input, layout)
        testing.expect_value(t, fixture.frame.order, game.order_of(hex))
        input.pointer.runs = true
        fixture_update(fixture, input, layout)
        testing.expect_value(t, fixture.frame.order, game.order_of(hex, runs = true))
      }
    }
  }
}

@(test)
the_number_of_samples_is_always_even :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  for resolution in shared.Resolution {
    fixture.rules.resolution = resolution
    fixture_update(fixture)
    samples := fixture.frame.stage.samples
    testing.expectf(t, samples >= 2 && samples % 2 == 0, "%v has %d samples", resolution, samples)
    testing.expect(t, samples <= shared.MAX_SAMPLES)
  }
}

@(test)
each_clip_has_a_pose_for_each_step_of_the_rules :: proc(t: ^testing.T) {
  assets := SCENE_ASSETS
  pack, opened := shared.pack_open(assets[.Camp].models)
  testing.expect(t, opened)
  poses := [game.Activity]int {
    .Stand  = 1,
    .Fidget = game.FIDGET_UNITS / game.POSE_UNITS,
    .Walk   = game.WALK_UNITS,
    .Use    = game.USE_UNITS / game.POSE_UNITS,
    .Shoot  = game.SHOOT_UNITS / game.POSE_UNITS,
    .Reload = game.RELOAD_UNITS / game.POSE_UNITS,
    .Hurt   = game.HURT_UNITS / game.POSE_UNITS,
    .Fall   = game.FALL_UNITS / game.POSE_UNITS,
    .Down   = game.FALL_UNITS / game.POSE_UNITS,
    .Away   = 1,
    .Sleep  = 1,
    .Play   = 1,
    .Love   = 1,
    .Run    = game.WALK_UNITS,
    .Work   = game.FIDGET_UNITS / game.POSE_UNITS,
    .Talk   = game.FIDGET_UNITS / game.POSE_UNITS,
  }
  PEACEFUL :: bit_set[game.Activity]{.Stand, .Fidget, .Walk, .Use}
  FIGHTING :: bit_set[game.Activity]{.Stand, .Walk, .Shoot, .Reload, .Hurt, .Fall, .Down}
  for id in game.Actor_Id {
    if id == .Cat || id == .Cart {
      continue
    }
    for armed in ([?]bool{false, true}) {
      if armed ? id not_in game.FIGHTERS : id == .Raider {
        continue
      }
      activities := FIGHTING if armed else PEACEFUL
      if id in game.STRANGERS {
        activities += {.Work, .Talk}
        activities -= {.Use}
      }
      if id == .Raider {
        activities += {.Fidget}
      }
      if id == game.PLAYER {
        activities += {.Run}
      }
      for activity in activities {
        buffer: [shared.PACK_NAME]u8
        name := actor_mesh(buffer[:], id, .Drifter, activity, armed)
        mesh, found := shared.pack_mesh(&pack, name)
        if !testing.expectf(t, found, "The pack has no %s", name) {
          continue
        }
        frames := int(pack.meshes[mesh].frames)
        testing.expectf(
          t,
          frames == poses[activity] || (activity == .Stand && !armed),
          "%s has %d poses, not %d",
          name,
          frames,
          poses[activity],
        )
        first := pack.meshes[mesh].first_index
        for pose in pack.meshes[mesh:][:frames] {
          testing.expectf(t, pose.first_index == first, "%s has more than one triangle list", name)
        }
      }
    }
  }
}

@(test)
each_character_has_its_clips :: proc(t: ^testing.T) {
  assets := SCENE_ASSETS
  pack, ok := shared.pack_open(assets[.Camp].models)
  testing.expect(t, ok)
  for character in game.Character {
    for activity in ([?]game.Activity{.Stand, .Walk, .Run, .Use, .Fidget}) {
      buffer: [shared.PACK_NAME]u8
      name := actor_mesh(buffer[:], game.FIRST_GUEST, character, activity, false)
      _, found := shared.pack_mesh(&pack, name)
      testing.expectf(t, found, "The pack has no %s", name)
    }
  }
}

@(test)
a_pasted_address_replaces_the_old_one :: proc(t: ^testing.T) {
  LONG :: "https://relaxed-camp-with-a-long-name.example.com/?server=relaxed-camp-with-a-long-name.example.com"
  fixture := fixture_create()
  defer free(fixture)
  fixture.view.menu = {
    page = .Together,
    item = 2,
  }
  input := shared.View_Input {
    seconds = 1.0 / 60,
    pasted  = true,
  }
  append(&input.typed, LONG)
  fixture_update(fixture, input)
  testing.expect_value(t, shared.text_of(&fixture.settings.server), LONG)
  input = {
    seconds = 1.0 / 60,
    erased  = 1,
  }
  append(&input.typed, "k")
  fixture_update(fixture, input)
  testing.expect(t, strings.has_suffix(shared.text_of(&fixture.settings.server), ".cok"))
  testing.expect_value(t, len(shared.text_of(&fixture.settings.server)), len(LONG))
}

@(private = "file")
press :: proc(fixture: ^Fixture, pressed: shared.Actions, input := shared.View_Input{}) {
  input := input
  input.seconds = 1.0 / 60
  input.pressed = pressed
  fixture_update(fixture, input)
}

@(test)
the_game_waits_on_the_start_page_for_a_choice :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  menu := &fixture.view.menu
  press(fixture, {}, {starting = true})
  testing.expect_value(t, menu.page, Page.Start)
  testing.expect(t, fixture.frame.paused && fixture.frame.blocked)
  press(fixture, {})
  testing.expect(t, fixture.frame.paused)
  press(fixture, {.Primary})
  testing.expect_value(t, menu.page, Page.Closed)
  testing.expect(t, !fixture.frame.paused && !fixture.frame.blocked)
  testing.expect_value(t, fixture.frame.online, shared.Online_Request.None)
  press(fixture, {.Menu})
  testing.expect_value(t, menu.page, Page.Main)
}

@(test)
a_page_goes_back_to_the_page_that_opened_it :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  menu := &fixture.view.menu
  press(fixture, {}, {starting = true})
  for page in ([?]Page{.Together, .Settings, .Controls}) {
    press(fixture, {.Down})
    item := menu.item
    press(fixture, {.Primary})
    testing.expect_value(t, menu.page, page)
    press(fixture, {.Menu})
    testing.expect_value(t, menu.page, Page.Start)
    testing.expect_value(t, menu.item, item)
  }
  press(fixture, {.Menu})
  testing.expect_value(t, menu.page, Page.Closed)
  press(fixture, {.Menu})
  press(fixture, {.Down})
  press(fixture, {.Primary})
  testing.expect_value(t, menu.page, Page.Settings)
  press(fixture, {.Menu})
  testing.expect_value(t, menu.page, Page.Main)
  testing.expect_value(t, menu.item, 1)
}

@(test)
the_start_page_closes_in_the_camp_of_a_server :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  press(fixture, {}, {starting = true, online = {state = .Joining}})
  testing.expect_value(t, fixture.view.menu.page, Page.Start)
  press(fixture, {}, {online = {state = .Playing}})
  testing.expect_value(t, fixture.view.menu.page, Page.Closed)
  testing.expect(t, !fixture.frame.paused)
}

@(test)
the_game_waits_while_the_browser_asks_for_a_server :: proc(t: ^testing.T) {
  fixture := fixture_create()
  defer free(fixture)
  press(fixture, {}, {asking = true})
  testing.expect(t, fixture.frame.paused && fixture.frame.blocked)
  press(fixture, {})
  testing.expect(t, !fixture.frame.paused && !fixture.frame.blocked)
}

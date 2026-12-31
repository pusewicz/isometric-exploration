#+build !js
#+build !freestanding
package game

import "core:testing"

import "../shared"

@(private = "file")
calm :: proc(state: ^State, seed: u64) {
  state_init(state, seed)
  state.fight.on = false
}

@(private = "file")
talk_to :: proc(t: ^testing.T, state: ^State, id: Actor_Id) -> bool {
  for _ in 0 ..< 40 * shared.TICKS_PER_SECOND {
    stranger := &state.actors[id]
    order := shared.NO_ORDER
    if state.actors[PLAYER].talks == nil {
      order = order_of(stranger.hex)
    }
    state_step(state, {order = order})
    if state.dialog.open {
      testing.expect_value(t, topic_rule(state.dialog.topic).who, id)
      return true
    }
  }
  testing.expectf(t, false, "%v does not answer", id)
  return false
}

@(private = "file")
say :: proc(t: ^testing.T, state: ^State, reply: Reply) -> bool {
  for shown, row in dialog_replies(state) {
    if shown == reply {
      state_step(state, {order = order_of_reply(row)})
      return true
    }
  }
  testing.expectf(t, false, "%v is not an answer to %v", reply, state.dialog.topic)
  return false
}

@(test)
the_posts_are_free_and_can_be_reached :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, PINNED_SEEDS)
  start := state.actors[PLAYER].hex
  path: Path
  for posts, id in POSTS {
    if id not_in STRANGERS {
      continue
    }
    for post in posts {
      testing.expectf(t, path_find(state, start, post, PLAYER, &path), "%v: %v", id, post)
      testing.expectf(t, level_room(post) >= 5, "%v: %v has no room", id, post)
      for spot, kind in LEVEL_SPOTS {
        testing.expectf(
          t,
          hex_distance(spot.hex, post) > 1,
          "%v is at the place of %v",
          post,
          kind,
        )
      }
      _, taken := level_spot(post)
      testing.expectf(t, !taken, "%v: a click on %v uses a thing", id, post)
      testing.expectf(t, !level_is_indoor(post), "%v: %v is indoors", id, post)
    }
  }
  testing.expect(t, path_find(state, start, ROAD_END, PLAYER, &path))
}

@(test)
the_cart_follows_the_peddler :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  calm(state, 2)
  peddler, cart := &state.actors[.Peddler], &state.actors[.Cart]
  moved := 0
  last := cart.hex
  for _ in 0 ..< 240 * shared.TICKS_PER_SECOND {
    state_step(state, {})
    testing.expect_value(t, hex_distance(peddler.hex, cart.hex), 1)
    testing.expect_value(t, cart.activity == .Walk, peddler.activity == .Walk)
    testing.expect(t, hex_distance(last, cart.hex) <= 1)
    if !testing.expect(t, state_is_valid(state)) {
      return
    }
    moved += int(last != cart.hex)
    last = cart.hex
  }
  testing.expectf(t, moved > 20, "the cart moved %v times", moved)
}

@(test)
all_strangers_meet_and_talk :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  calm(state, 4)
  met: bit_set[Meeting]
  lines: [Meeting]bit_set[0 ..< MEET_LINES]
  for _ in 0 ..< MEETING_TICKS * len(Meeting) {
    state_step(state, {})
    if meeting, line, speaker, ok := meeting_line(state); ok {
      met += {meeting}
      lines[meeting] += {line}
      testing.expect(t, speaker in STRANGERS)
    }
  }
  testing.expect_value(t, card(met), len(Meeting))
  for one, meeting in lines {
    testing.expectf(t, card(one) == MEET_LINES, "%v has only the lines %v", meeting, one)
  }
}

@(test)
the_peddler_leaves_at_night_and_comes_back :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  calm(state, 5)
  time_set(state, 20 * HOUR_TICKS)
  away, slept := false, false
  for _ in 0 ..< 12 * HOUR_TICKS {
    state_step(state, {})
    away |= state.actors[.Peddler].activity == .Away
    slept |= state.actors[.Beggar].activity == .Sleep
    testing.expect_value(
      t,
      state.actors[.Cart].activity == .Away,
      state.actors[.Peddler].activity == .Away,
    )
  }
  testing.expect(t, away && slept)
  testing.expect(t, state.actors[.Peddler].activity != .Away)
}

@(test)
a_pinned_picture_has_no_strangers :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  state_init(state, 7 * PINNED_SEEDS)
  for id in STRANGERS + {.Cart} {
    testing.expect_value(t, state.actors[id].activity, Activity.Away)
  }
}

@(test)
the_favors_open_the_door :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  calm(state, 6)
  talk_to(t, state, .Doorman)
  testing.expect_value(t, state.dialog.topic, Topic.Doorman_Hello)
  for reply in dialog_replies(state) {
    testing.expect(t, reply != .Have_Key)
  }
  say(t, state, .With_Whom)
  say(t, state, .May_Knock)
  say(t, state, .Bye)
  testing.expect(t, !state.dialog.open)
  talk_to(t, state, .Beggar)
  say(t, state, .Why_Button)
  say(t, state, .Will_Look)
  talk_to(t, state, .Peddler)
  say(t, state, .Ask_Button)
  say(t, state, .Not_Here)
  say(t, state, .Bye)
  talk_to(t, state, .Sounder)
  say(t, state, .What_Measured)
  say(t, state, .Bye)
  talk_to(t, state, .Peddler)
  say(t, state, .Ask_Button)
  say(t, state, .Tell_Depth)
  testing.expect(t, .Button in state.save.facts)
  say(t, state, .Bye)
  talk_to(t, state, .Beggar)
  say(t, state, .Give_Button)
  testing.expect(t, .Coat in state.save.facts && .Button not_in state.save.facts)
  say(t, state, .Bye)
  talk_to(t, state, .Doorman)
  say(t, state, .Have_Key)
  say(t, state, .Look_Inside)
  testing.expect(t, .Opened in state.save.facts)
  say(t, state, .Bye)
  talk_to(t, state, .Doorman)
  testing.expect_value(t, state.dialog.topic, Topic.Doorman_Done)
}

@(test)
each_topic_can_be_left :: proc(t: ^testing.T) {
  used: bit_set[Reply;u32]
  reached: bit_set[Topic;u32]
  for topic in Topic {
    if topic == .None {
      continue
    }
    rule := topic_rule(topic)
    testing.expectf(t, rule.who in STRANGERS, "%v belongs to nobody", topic)
    reached += {topic_first(rule.who, {})}
    for bits in u32(0) ..< 1 << len(Fact) {
      facts := transmute(Facts)bits
      replies := topic_replies(topic, facts)
      ends := false
      for reply in replies {
        used += {reply}
        next := REPLIES[reply].next
        ends |= next == .None
        if next != .None {
          reached += {next}
          testing.expectf(t, topic_rule(next).who == rule.who, "%v goes to %v", topic, next)
        }
      }
      testing.expectf(t, ends, "%v has no end with %v", topic, facts)
      reached += {topic_first(rule.who, facts)}
    }
  }
  testing.expect_value(t, card(used), len(Reply))
  testing.expect_value(t, card(reached), len(Topic) - 1)
}

@(test)
the_talk_uses_keys_and_ends_when_the_player_walks :: proc(t: ^testing.T) {
  state := new(State)
  defer free(state)
  calm(state, 8)
  if !talk_to(t, state, .Sounder) {
    return
  }
  state_step(state, {pressed = {.Down}})
  testing.expect_value(t, state.dialog.row, 1)
  state_step(state, {pressed = {.Primary}})
  testing.expect_value(t, state.dialog.topic, Topic.Sounder_Depth)
  testing.expect(t, !state.panel)
  for _ in 0 ..< 60 * shared.TICKS_PER_SECOND {
    state_step(state, {})
  }
  testing.expect(t, state.dialog.open)
  testing.expect_value(t, state.actors[.Sounder].activity, Activity.Talk)
  state_step(state, {order = order_of({22, 57})})
  testing.expect(t, !state.dialog.open)
  state.fight.on = true
}

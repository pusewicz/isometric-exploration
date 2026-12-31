package game

import "../protocol"
import "../shared"

MOST_REPLIES :: 4

Fact :: enum u8 {
  Wanted,
  Depth,
  Button,
  Coat,
  Opened,
}

Facts :: bit_set[Fact;u32]

ALL_FACTS :: ~Facts{}

Topic :: enum u8 {
  None,
  Peddler_Hello,
  Peddler_Boat,
  Peddler_Never,
  Peddler_Button,
  Peddler_Number,
  Peddler_Pale,
  Peddler_Done,
  Beggar_Hello,
  Beggar_Sea,
  Beggar_Sell,
  Beggar_Coat,
  Beggar_Thanks,
  Beggar_Done,
  Beggar_Key,
  Sounder_Hello,
  Sounder_Stilts,
  Sounder_Depth,
  Sounder_Rising,
  Sounder_Zero,
  Doorman_Hello,
  Doorman_Whom,
  Doorman_Behind,
  Doorman_Knock,
  Doorman_Open,
  Doorman_Waves,
  Doorman_Done,
  Doorman_Who,
}

Reply :: enum u8 {
  Bye,
  No_Water,
  Stays_Away,
  Ask_Button,
  Not_Here,
  Tell_Depth,
  What_To_Row,
  What_Owned,
  Why_Button,
  Give_Button,
  Sell_It,
  Will_Look,
  Which_Door,
  Why_Stilts,
  What_Measured,
  So_Far,
  And_At_Zero,
  With_Whom,
  What_Behind,
  May_Knock,
  Have_Key,
  Look_Inside,
  Who_Asked,
}

Reply_Rule :: struct {
  next:  Topic,
  needs: Facts,
  lacks: Facts,
}

@(rodata)
REPLIES := [Reply]Reply_Rule {
  .Bye = {},
  .No_Water = {next = .Peddler_Boat},
  .Stays_Away = {next = .Peddler_Never},
  .Ask_Button = {next = .Peddler_Button, needs = {.Wanted}, lacks = {.Button, .Coat}},
  .Not_Here = {next = .Peddler_Number, lacks = {.Depth}},
  .Tell_Depth = {next = .Peddler_Pale, needs = {.Depth}, lacks = {.Button, .Coat}},
  .What_To_Row = {next = .Peddler_Boat},
  .What_Owned = {next = .Beggar_Sea},
  .Why_Button = {next = .Beggar_Coat, lacks = {.Coat}},
  .Give_Button = {next = .Beggar_Thanks, needs = {.Button}, lacks = {.Coat}},
  .Sell_It = {next = .Beggar_Sell},
  .Will_Look = {},
  .Which_Door = {next = .Beggar_Key},
  .Why_Stilts = {next = .Sounder_Stilts},
  .What_Measured = {next = .Sounder_Depth},
  .So_Far = {next = .Sounder_Rising},
  .And_At_Zero = {next = .Sounder_Zero},
  .With_Whom = {next = .Doorman_Whom},
  .What_Behind = {next = .Doorman_Behind},
  .May_Knock = {next = .Doorman_Knock},
  .Have_Key = {next = .Doorman_Open, needs = {.Coat}, lacks = {.Opened}},
  .Look_Inside = {next = .Doorman_Waves},
  .Who_Asked = {next = .Doorman_Who},
}

Topic_Rule :: struct {
  who:     Actor_Id,
  gives:   Facts,
  takes:   Facts,
  replies: [dynamic; MOST_REPLIES]Reply,
}

Dialog :: struct {
  open:  bool,
  topic: Topic,
  row:   int,
  turns: int,
}

Shown_Replies :: [dynamic; MOST_REPLIES]Reply

topic_rule :: proc(topic: Topic) -> (rule: Topic_Rule) {
  switch topic {
  case .None:
  case .Peddler_Hello:
    rule.who = .Peddler
    append(&rule.replies, Reply.No_Water, Reply.Ask_Button, Reply.Bye)
  case .Peddler_Boat:
    rule.who = .Peddler
    append(&rule.replies, Reply.Stays_Away, Reply.Bye)
  case .Peddler_Never:
    rule.who = .Peddler
    append(&rule.replies, Reply.Ask_Button, Reply.Bye)
  case .Peddler_Button:
    rule.who = .Peddler
    append(&rule.replies, Reply.Not_Here, Reply.Tell_Depth, Reply.Bye)
  case .Peddler_Number:
    rule.who = .Peddler
    append(&rule.replies, Reply.Bye)
  case .Peddler_Pale:
    rule.who = .Peddler
    rule.gives = {.Button}
    append(&rule.replies, Reply.Bye)
  case .Peddler_Done:
    rule.who = .Peddler
    append(&rule.replies, Reply.What_To_Row, Reply.Bye)
  case .Beggar_Hello:
    rule.who = .Beggar
    append(&rule.replies, Reply.What_Owned, Reply.Why_Button, Reply.Give_Button, Reply.Bye)
  case .Beggar_Sea:
    rule.who = .Beggar
    append(&rule.replies, Reply.Sell_It, Reply.Why_Button, Reply.Bye)
  case .Beggar_Sell:
    rule.who = .Beggar
    append(&rule.replies, Reply.Why_Button, Reply.Bye)
  case .Beggar_Coat:
    rule.who = .Beggar
    rule.gives = {.Wanted}
    append(&rule.replies, Reply.Give_Button, Reply.Will_Look)
  case .Beggar_Thanks:
    rule.who = .Beggar
    rule.gives = {.Coat}
    rule.takes = {.Button}
    append(&rule.replies, Reply.Which_Door, Reply.Bye)
  case .Beggar_Done:
    rule.who = .Beggar
    append(&rule.replies, Reply.Which_Door, Reply.What_Owned, Reply.Bye)
  case .Beggar_Key:
    rule.who = .Beggar
    append(&rule.replies, Reply.Bye)
  case .Sounder_Hello:
    rule.who = .Sounder
    append(&rule.replies, Reply.Why_Stilts, Reply.What_Measured, Reply.Bye)
  case .Sounder_Stilts:
    rule.who = .Sounder
    append(&rule.replies, Reply.So_Far, Reply.What_Measured, Reply.Bye)
  case .Sounder_Depth:
    rule.who = .Sounder
    rule.gives = {.Depth}
    append(&rule.replies, Reply.And_At_Zero, Reply.Bye)
  case .Sounder_Rising:
    rule.who = .Sounder
    append(&rule.replies, Reply.What_Measured, Reply.Bye)
  case .Sounder_Zero:
    rule.who = .Sounder
    append(&rule.replies, Reply.Bye)
  case .Doorman_Hello:
    rule.who = .Doorman
    append(&rule.replies, Reply.With_Whom, Reply.What_Behind, Reply.Have_Key, Reply.Bye)
  case .Doorman_Whom:
    rule.who = .Doorman
    append(&rule.replies, Reply.What_Behind, Reply.May_Knock, Reply.Bye)
  case .Doorman_Behind:
    rule.who = .Doorman
    append(&rule.replies, Reply.Have_Key, Reply.May_Knock, Reply.Bye)
  case .Doorman_Knock:
    rule.who = .Doorman
    append(&rule.replies, Reply.What_Behind, Reply.Bye)
  case .Doorman_Open:
    rule.who = .Doorman
    append(&rule.replies, Reply.Look_Inside, Reply.Bye)
  case .Doorman_Waves:
    rule.who = .Doorman
    rule.gives = {.Opened}
    append(&rule.replies, Reply.Bye)
  case .Doorman_Done:
    rule.who = .Doorman
    append(&rule.replies, Reply.Who_Asked, Reply.May_Knock, Reply.Bye)
  case .Doorman_Who:
    rule.who = .Doorman
    append(&rule.replies, Reply.Bye)
  }
  return rule
}

topic_first :: proc(who: Actor_Id, facts: Facts) -> Topic {
  #partial switch who {
  case .Peddler:
    return .Peddler_Done if facts & {.Button, .Coat} != {} else .Peddler_Hello
  case .Beggar:
    return .Beggar_Done if .Coat in facts else .Beggar_Hello
  case .Sounder:
    return .Sounder_Hello
  case .Doorman:
    return .Doorman_Done if .Opened in facts else .Doorman_Hello
  }
  return .None
}

topic_replies :: proc(topic: Topic, facts: Facts) -> (shown: Shown_Replies) {
  rule := topic_rule(topic)
  for reply in rule.replies {
    if REPLIES[reply].needs <= facts && REPLIES[reply].lacks & facts == {} {
      append(&shown, reply)
    }
  }
  return shown
}

dialog_replies :: proc(state: ^State) -> Shown_Replies {
  return topic_replies(state.dialog.topic, state.save.facts)
}

@(private)
dialog_take :: proc(state: ^State, input: ^shared.Input) {
  dialog := &state.dialog
  if !dialog.open {
    return
  }
  replies := dialog_replies(state)
  chosen := -1
  if row, ok := order_reply(input.order); ok {
    chosen = row
    input.order = shared.NO_ORDER
  } else if .Primary in input.pressed {
    chosen = dialog.row
  }
  step := int(.Down in input.pressed) - int(.Up in input.pressed)
  dialog.row = (dialog.row + step + len(replies)) % len(replies)
  input.pressed -= {.Primary, .Up, .Down}
  if chosen >= 0 && chosen < len(replies) {
    state.changes += 1
    topic_open(state, REPLIES[replies[chosen]].next)
  }
}

@(private = "file")
topic_open :: proc(state: ^State, topic: Topic) {
  dialog := &state.dialog
  if topic == .None {
    dialog_leave(state)
    return
  }
  rule := topic_rule(topic)
  facts := (state.save.facts + rule.gives) - rule.takes
  if facts != state.save.facts {
    state.save.facts = facts
    state.save_revision += 1
  }
  dialog.topic = topic
  dialog.row = 0
  dialog.turns += 1
}

@(private = "file")
dialog_leave :: proc(state: ^State) {
  player := &state.actors[PLAYER]
  player.talks = nil
  state.dialog.open = false
  state.dialog.topic = .None
  if state.online.role == .Client && state.online.wanted == nil {
    state.online.wanted = protocol.Walk{u32(hex_index(player.hex)), false}
  }
}

@(private)
dialog_step :: proc(state: ^State) {
  dialog := &state.dialog
  player := &state.actors[PLAYER]
  friend, wants := player.talks.?
  here :=
    wants &&
    state.fight.phase == .Quiet &&
    player.activity not_in MOVING &&
    stranger_is_in_reach(state, player, friend)
  if dialog.open {
    if !here || topic_rule(dialog.topic).who != friend {
      dialog.open = false
      dialog.topic = .None
    }
    return
  }
  if here && state.actors[friend].activity not_in MOVING {
    dialog.open = true
    state.panel = false
    topic_open(state, topic_first(friend, state.save.facts))
  }
}

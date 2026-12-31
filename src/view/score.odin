package view

import "../game"
import "../shared"

@(private)
BATTLE_RISE_TICKS :: shared.TICKS_PER_SECOND / 2
@(private)
BATTLE_SETTLE_TICKS :: 4 * shared.TICKS_PER_SECOND
@(private)
CALM_GAIN :: 0.6
@(private)
BATTLE_GAIN :: 0.6
@(private)
ALARM_GAIN :: 0.7

Score :: struct {
  battle: f32,
  tick:   u64,
}

@(private)
score_init :: proc(score: ^Score, rules: ^game.State) {
  score.battle = 0 if rules.fight.phase == .Quiet else 1
  score.tick = rules.tick
}

@(private)
score_step :: proc(score: ^Score, rules: ^game.State) {
  ticks := f32(rules.tick - min(score.tick, rules.tick))
  score.tick = rules.tick
  if rules.fight.phase == .Quiet {
    score.battle = max(score.battle - ticks / BATTLE_SETTLE_TICKS, 0)
  } else {
    score.battle = min(score.battle + ticks / BATTLE_RISE_TICKS, 1)
  }
}

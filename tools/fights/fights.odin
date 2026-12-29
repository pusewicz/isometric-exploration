package fights

import "core:flags"
import "core:fmt"
import "core:os"
import "core:slice"

import "../../src/game"
import "../../src/shared"

Options :: struct {
  seeds: int `usage:"Play this number of seeds. The default is 500."`,
}

main :: proc() {
  options := Options {
    seeds = 500,
  }
  flags.parse_or_exit(&options, os.args)
  state := new(game.State)
  seconds: [dynamic]int
  losses: [dynamic]int
  shots, hits: int
  for seed in u64(1) ..= u64(options.seeds) {
    game.state_init(state, seed)
    ticks := 0
    for !game.bot_finished(state) && state.tick < shared.BOT_LIMIT_TICKS {
      before := state.fight.shots
      game.state_step(state, game.bot_input(state))
      ticks += int(state.fight.phase != .Quiet)
      if state.fight.shots > before {
        shots += 1
        hits += int(state.fight.shot.hit)
      }
    }
    append(&seconds, ticks / shared.TICKS_PER_SECOND)
    append(&losses, state.fight.losses)
  }
  if options.seeds < 1 || shots == 0 {
    fmt.println("No shots")
    return
  }
  slice.sort(seconds[:])
  slice.sort(losses[:])
  middle, high, last := options.seeds / 2, options.seeds * 9 / 10, options.seeds - 1
  fmt.printfln(
    "Seconds in fights: median %d, 90 %% below %d, longest %d",
    seconds[middle],
    seconds[high],
    seconds[last],
  )
  fmt.printfln(
    "Losses before the win: median %d, 90 %% below %d, most %d, total %d in %d games",
    losses[middle],
    losses[high],
    losses[last],
    slice.reduce(losses[:], 0, proc(sum, value: int) -> int {return sum + value}),
    options.seeds,
  )
  fmt.printfln("Shots: %d, hits %d %%", shots, hits * 100 / shots)
}

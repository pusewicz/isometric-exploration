#+build !js
package main

import "core:testing"

@(test)
timings_keep_the_newest_frames :: proc(t: ^testing.T) {
  table := new(Timing_Table)
  defer free(table)
  timing_add(table, .Processor, "View", 5)
  testing.expect_value(t, len(table.rows), 0)
  table.open = true
  for _ in 0 ..< TIMING_FRAMES {
    timing_add(table, .Processor, "View", 100)
  }
  for index in 1 ..= TIMING_FRAMES {
    timing_add(table, .Processor, "View", f64(index))
  }
  timing_add(table, .Graphics, "View", 7)
  testing.expect_value(t, len(table.rows), 2)
  middle, highest := timing_summary(&table.rows[0])
  testing.expect_value(t, middle, TIMING_FRAMES / 2 + 1)
  testing.expect_value(t, highest, TIMING_FRAMES)
  middle, _ = timing_summary(&table.rows[1])
  testing.expect_value(t, middle, 7)
}

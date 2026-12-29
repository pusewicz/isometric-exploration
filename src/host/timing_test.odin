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
  for age in ([?]int{0, 1, TIMING_FRAMES - 1}) {
    value, found := timing_at(&table.rows[0], age)
    testing.expect(t, found)
    testing.expect_value(t, value, f64(TIMING_FRAMES - age))
  }
  timing_add(table, .Processor, "View", 500)
  newest, _ := timing_at(&table.rows[0], 0)
  oldest, _ := timing_at(&table.rows[0], TIMING_FRAMES - 1)
  testing.expect_value(t, newest, 500)
  testing.expect_value(t, oldest, 2)
  _, found := timing_at(&table.rows[0], TIMING_FRAMES)
  testing.expect(t, !found)
  timing_add(table, .Graphics, "View", 7)
  testing.expect_value(t, len(table.rows), 2)
  middle, highest := timing_summary(&table.rows[0])
  testing.expect_value(t, middle, TIMING_FRAMES / 2 + 2)
  testing.expect_value(t, highest, 500)
  middle, _ = timing_summary(&table.rows[1])
  testing.expect_value(t, middle, 7)
}

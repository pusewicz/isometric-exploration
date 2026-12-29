package main

import "core:fmt"
import "core:log"
import "core:slice"
import "core:strings"
import "core:time"
import "vendor:microui"

import "engine:gpu"

TIMING_FRAMES :: 120
@(private = "file")
MAX_TIMING_ROWS :: 24
@(private = "file")
TIMING_WIDTH :: 300
@(private = "file")
TIMING_HEIGHT :: 430

Timing_Group :: enum {
  Processor,
  Graphics,
}

Timing_Row :: struct {
  group:  Timing_Group,
  name:   string,
  values: [dynamic; TIMING_FRAMES]f64,
  next:   int,
}

Timing_Table :: struct {
  open: bool,
  rows: [dynamic; MAX_TIMING_ROWS]Timing_Row,
}

timing_add :: proc(table: ^Timing_Table, group: Timing_Group, name: string, milliseconds: f64) {
  if !table.open {
    return
  }
  found: ^Timing_Row
  for &row in table.rows {
    if row.group == group && row.name == name {
      found = &row
      break
    }
  }
  if found == nil {
    if len(table.rows) == MAX_TIMING_ROWS {
      return
    }
    append(&table.rows, Timing_Row{group = group, name = name})
    found = &table.rows[len(table.rows) - 1]
  }
  if len(found.values) < TIMING_FRAMES {
    append(&found.values, milliseconds)
  } else {
    found.values[found.next] = milliseconds
    found.next = (found.next + 1) % TIMING_FRAMES
  }
}

timing_add_since :: proc(table: ^Timing_Table, name: string, start: time.Tick) {
  timing_add(table, .Processor, name, time.duration_milliseconds(time.tick_since(start)))
}

timing_take_graphics :: proc(table: ^Timing_Table) {
  gpu.timings_enable(table.open)
  total: f64
  passes := gpu.timings_take()
  for pass in passes {
    timing_add(table, .Graphics, pass.name, pass.milliseconds)
    total += pass.milliseconds
  }
  if len(passes) > 0 {
    timing_add(table, .Graphics, "All passes", total)
  }
}

timing_summary :: proc(row: ^Timing_Row) -> (middle, highest: f64) {
  if len(row.values) == 0 {
    return 0, 0
  }
  sorted := row.values
  slice.sort(sorted[:])
  return sorted[len(sorted) / 2], sorted[len(sorted) - 1]
}

timing_log :: proc(table: ^Timing_Table) {
  text := strings.builder_make(context.temp_allocator)
  for &row in table.rows {
    middle, highest := timing_summary(&row)
    fmt.sbprintf(
      &text,
      "\n  %v, %s: median %.3f ms, highest %.3f ms",
      row.group,
      row.name,
      middle,
      highest,
    )
  }
  log.infof("Timings:%s", strings.to_string(text))
}

timing_window :: proc(table: ^Timing_Table, ui: ^microui.Context) {
  if !microui.begin_window(ui, "Timing (F2)", {10, 10, TIMING_WIDTH, TIMING_HEIGHT}, {.NO_CLOSE}) {
    return
  }
  defer microui.end_window(ui)
  microui.layout_row(ui, {100, 100, -1})
  if .SUBMIT in microui.button(ui, "Reset times") {
    clear(&table.rows)
  }
  if .SUBMIT in microui.button(ui, "Log times") {
    timing_log(table)
  }
  microui.label(ui, "")
  for group in Timing_Group {
    microui.layout_row(ui, {130, 65, -1})
    microui.label(ui, "Processor" if group == .Processor else "Graphics card")
    microui.label(ui, "median ms")
    microui.label(ui, "highest ms")
    if group == .Graphics && !gpu.timings_supported() {
      microui.layout_row(ui, {-1})
      microui.label(ui, "No timestamps on this system")
      continue
    }
    for &row in table.rows {
      if row.group != group {
        continue
      }
      middle, highest := timing_summary(&row)
      microui.label(ui, row.name)
      microui.label(ui, fmt.tprintf("%.3f", middle))
      microui.label(ui, fmt.tprintf("%.3f", highest))
    }
  }
}

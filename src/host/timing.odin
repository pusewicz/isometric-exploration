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
PROCESSOR_ROWS :: 16
@(private = "file")
MAX_TIMING_ROWS :: PROCESSOR_ROWS + gpu.MAX_TIMINGS + gpu.MAX_RAY_TIMINGS + 1
@(private = "file")
TIMING_WIDTH :: 400
TIMING_TITLE :: "Timing (F2)"
@(private = "file")
TIMING_HEIGHT :: 490
@(private = "file")
FRAME_GRAPH_HEIGHT :: 48
@(private = "file")
FRAME_GOAL :: 1000.0 / 60.0
FRAME_ROW :: "Time between frames"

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

timing_at :: proc(row: ^Timing_Row, age: int) -> (value: f64, found: bool) {
  count := len(row.values)
  if age < 0 || age >= count {
    return 0, false
  }
  newest := row.next + count - 1
  return row.values[(newest - age) % count], true
}

@(private = "file")
timing_graph :: proc(ui: ^microui.Context, row: ^Timing_Row, place: microui.Rect, top, goal: f64) {
  microui.draw_rect(ui, place, {20, 20, 20, 255})
  wide := place.w / TIMING_FRAMES
  for age in 0 ..< TIMING_FRAMES {
    value := timing_at(row, age) or_break
    high := clamp(i32(value / max(top, 0.001) * f64(place.h) + 0.5), 1, place.h)
    color :=
      microui.Color{230, 120, 60, 255} if goal > 0 && value > goal * 1.1 else {110, 180, 150, 255}
    bar := microui.Rect {
      place.x + place.w - i32(age + 1) * wide,
      place.y + place.h - high,
      wide,
      high,
    }
    microui.draw_rect(ui, bar, color)
  }
  if goal > 0 {
    line := place.y + place.h - i32(goal / top * f64(place.h) + 0.5)
    microui.draw_rect(ui, {place.x, line, place.w, 1}, {230, 230, 230, 255})
  }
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

timing_window :: proc(table: ^Timing_Table, ui: ^microui.Context, room: [2]i32) {
  width := min(TIMING_WIDTH, room.x - 2)
  left := min(10, room.x - width - 1)
  place := microui.Rect{left, 10, width, min(TIMING_HEIGHT, room.y - 20)}
  window := microui.get_container(ui, TIMING_TITLE)
  window.open = true
  if !microui.begin_window(ui, TIMING_TITLE, place) {
    return
  }
  defer microui.end_window(ui)
  table.open = bool(window.open)
  microui.layout_row(ui, {100, 100, -1})
  if .SUBMIT in microui.button(ui, "Reset times") {
    clear(&table.rows)
  }
  if .SUBMIT in microui.button(ui, "Log times") {
    timing_log(table)
  }
  microui.label(ui, "")
  for &row in table.rows {
    if row.name == FRAME_ROW {
      _, highest := timing_summary(&row)
      microui.layout_row(ui, {-1}, FRAME_GRAPH_HEIGHT)
      timing_graph(ui, &row, microui.layout_next(ui), max(highest, FRAME_GOAL * 2), FRAME_GOAL)
    }
  }
  for group in Timing_Group {
    microui.layout_row(ui, {125, TIMING_FRAMES, 55, -1})
    microui.label(ui, "Processor" if group == .Processor else "Graphics card")
    microui.label(ui, "")
    microui.label(ui, "median")
    microui.label(ui, "highest")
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
      timing_graph(ui, &row, microui.layout_next(ui), highest, 0)
      microui.label(ui, fmt.tprintf("%.3f", middle))
      microui.label(ui, fmt.tprintf("%.3f", highest))
    }
  }
}

#+build js
package gpu

import "webgpu:wgpu"

@(private)
timing_begin :: proc(
  commands: ^Commands,
  writes: ^wgpu.PassTimestampWrites,
) -> ^wgpu.PassTimestampWrites {
  return nil
}

@(private)
timing_resolve :: proc(commands: ^Commands) {
}

@(private)
timing_read :: proc(set: ^Timing_Set) {
}

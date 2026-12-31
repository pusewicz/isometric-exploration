# frozen_string_literal: true

require "open3"

ROOT = File.expand_path("..", __dir__)
SHEET = "#{ROOT}/assets/fire.png".freeze
TABLE = "#{ROOT}/src/shared/fire_data.blood".freeze
SHADER_DATA = "#{ROOT}/src/passes/shaders/fire_data.slang".freeze
SOURCE_GRID = [15, 4].freeze
SOURCE_ROWS = (24...236)
SOURCE_HEIGHT = 256
CELL = [80, 128].freeze
COLUMNS = 8
FRAMES = 48
FADE = 8
GLOW_DEVIATION = 0.166

def pipe(input, *command)
  output, status = Open3.capture2(*command, stdin_data: input, binmode: true)
  abort "#{command.first} failed" unless status.success?
  output
end

def source_frames(path)
  columns, rows = SOURCE_GRID
  wide, high = CELL
  cell = [wide, SOURCE_HEIGHT * high / SOURCE_ROWS.size]
  size = [columns * cell[0], rows * cell[1]]
  heat = pipe("", "magick", path, "-background", "black", "-alpha", "remove", "-channel", "RGB", "-separate",
              "-evaluate-sequence", "mean", "-resize", "#{size.join("x")}!", "-depth", "8", "gray:-").bytes
  top = SOURCE_ROWS.begin * high / SOURCE_ROWS.size
  Array.new(columns * rows) do |index|
    left = index % columns * cell[0]
    first = index / columns * cell[1] + top
    Array.new(high) { |row| heat[(first + row) * size[0] + left, wide] }.flatten
  end
end

def distance(one, other) = one.zip(other).sum { |a, b| (a - b).abs }

def loop_frames(frames)
  starts = (0..frames.size - FRAMES - FADE)
  start = starts.min_by { |first| (0...FADE).sum { |step| distance(frames[first + step], frames[first + FRAMES + step]) } }
  Array.new(FRAMES) do |index|
    frame = frames[start + index]
    next frame if index >= FADE

    part = (index + 1.0) / (FADE + 1)
    frame.zip(frames[start + FRAMES + index]).map { |new, old| (old + (new - old) * part).round }
  end
end

def clear_edges(frame)
  wide = CELL[0]
  frame.each_with_index.map { |heat, index| index < wide || [0, wide - 1].include?(index % wide) ? 0 : heat }
end

def glows(frames)
  sums = frames.map { |frame| frame.sum.to_f }
  mean = sums.sum / sums.size
  deviation = Math.sqrt(sums.sum { |sum| (sum / mean - 1)**2 } / sums.size)
  sums.map { |sum| 1 + (sum / mean - 1) * GLOW_DEVIATION / deviation }
end

frames = loop_frames(source_frames(ARGV.fetch(0))).map { |frame| clear_edges(frame) }
wide, high = CELL
rows = FRAMES / COLUMNS
pixels = Array.new(rows * high) do |y|
  Array.new(COLUMNS) { |column| frames[y / high * COLUMNS + column][y % high * wide, wide] }
end
pipe(pixels.flatten.pack("C*"), "magick", "-size", "#{COLUMNS * wide}x#{rows * high}", "-depth", "8", "gray:-", "-strip", "PNG32:#{SHEET}")
values = glows(frames).map { |glow| format("  %.3f,\n", glow) }
File.write(TABLE, <<~BLOOD)
  namespace shared

  pub const FIRE_CELL: I2 = I2 { x: #{CELL.first}, y: #{CELL.last} }
  pub const FIRE_COLUMNS: u64 = #{COLUMNS}
  pub const FIRE_FRAMES: u64 = #{FRAMES}

  pub const FIRE_GLOW: [f32; #{FRAMES}] = [
  #{values.join}]
BLOOD
File.write(SHADER_DATA, <<~SLANG)
  #ifndef FIRE_DATA_SLANG
  #define FIRE_DATA_SLANG

  static const float2 FIRE_CELL = float2(#{CELL.map(&:to_f).join(", ")});
  static const float2 FIRE_GRID = float2(#{COLUMNS.to_f}, #{rows.to_f});

  #endif
SLANG
steps = Array.new(FRAMES) { |index| distance(frames[index], frames[(index + 1) % FRAMES]) }
puts format("The step from the last frame to the first is %.2f of the usual step", steps.last * FRAMES / steps.sum.to_f)

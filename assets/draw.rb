# frozen_string_literal: true

require "zlib"

SPRITE_DIR = "#{__dir__}/sprites".freeze
SOLID_SIZE = [4, 4].freeze
GLYPH_SIZE = [6, 8].freeze
GLYPH_COLUMNS = 16
CLEAR = [0, 0, 0, 0].freeze
WHITE = [255, 255, 255, 255].freeze
DARK = [23, 28, 48, 255].freeze
CURSOR_SIZE = [24, 12].freeze
CURSOR_COLORS = { "walk" => [169, 214, 196], "use" => [240, 197, 102] }.freeze
CURSOR_DARKER = 0.42
CURSOR_FILL = 56
CURSOR_DOT = 3
ARROW_SIZE = 14
ARROW_COLOR = CURSOR_COLORS.fetch("walk")
ARROW_SIDES = { "left" => -1, nil => 0, "right" => 1 }.freeze
ARROW_HEIGHTS = { "up" => -1, nil => 0, "down" => 1 }.freeze

GLYPHS = %w[
  0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0008070300
  001C224100 0041221C00 2A1C7F1C2A 08083E0808 0080703000 0808080808 0000606000 2010080402
  3E5149453E 00427F4000 7249494946 2141494D33 1814127F10 2745454539 3C4A494931 4121110907
  3649494936 464949291E 0000140000 0040340000 0008142241 1414141414 0041221408 0201590906
  3E415D594E 7C1211127C 7F49494936 3E41414122 7F4141413E 7F49494941 7F09090901 3E41415173
  7F0808087F 00417F4100 2040413F01 7F08142241 7F40404040 7F021C027F 7F0408107F 3E4141413E
  7F09090906 3E4151215E 7F09192946 2649494932 03017F0103 3F4040403F 1F2040201F 3F4038403F
  6314081463 0304780403 6159494D43 007F414141 0204081020 004141417F 0402010204 4040404040
  0003070800 2054547840 7F28444438 3844444428 384444287F 3854545418 00087E0902 18A4A49C78
  7F08040478 00447D4000 2040403D00 7F10284400 00417F4000 7C04780478 7C08040478 3844444438
  FC18242418 18242418FC 7C08040408 4854545424 04043F4424 3C4040207C 1C2040201C 3C4030403C
  4428102844 4C9090907C 4464544C44 0008364100 0000770000 0041360800 0201020402
  2055547940 3845444538 3C4140217C 7815141578 3C4342433C 3E4140413E 7E01494A34 2214081422
  1C2222221C 3E2222223E 302C222C30
  20545478C0 3844464544 385454D498 00517F4400 7C08060578 3844464538 4854565524 4464564D44 4464554C44
  7C121192FC 3C42424325 7F4949C9C1 107F444040 7E0409117E 3C4242433D 444A4A4B32 6252534B46 6252534A46
].freeze

def write_sprite(name, width, height)
  chunk = ->(type, data) { [data.bytesize, type, data, Zlib.crc32(type + data)].pack("Na4a*N") }
  rows = Array.new(height) { |y| "\0".b + Array.new(width) { |x| yield x, y }.flatten.pack("C*") }.join
  File.binwrite("#{SPRITE_DIR}/#{name}.png", [
    "\x89PNG\r\n\x1A\n".b,
    chunk.call("IHDR", [width, height, 8, 6, 0, 0, 0].pack("NNC5")),
    chunk.call("IDAT", Zlib.deflate(rows, 9)),
    chunk.call("IEND", "")
  ].join)
end

def in_cursor?(x, y)
  wide, high = CURSOR_SIZE
  return false unless x.between?(0, wide - 1) && y.between?(0, high - 1)

  across = (x + 0.5 - wide / 2.0).abs / (wide / 2.0)
  down = (y + 0.5 - high / 2.0).abs / (high / 2.0)
  down <= 1 - across / 2
end

def beside(x, y)
  [[x + 1, y], [x - 1, y], [x, y + 1], [x, y - 1]]
end

def on_cursor_edge?(x, y)
  in_cursor?(x, y) && !beside(x, y).all? { |place| in_cursor?(*place) }
end

def cursor_depth(x, y)
  return 0 unless in_cursor?(x, y)
  return 1 if on_cursor_edge?(x, y)

  beside(x, y).any? { |place| on_cursor_edge?(*place) } ? 2 : 3
end

def cursor_pixel(x, y, color, active, dot)
  depth = cursor_depth(x, y)
  return CLEAR if depth.zero?

  away = (x + 0.5 - CURSOR_SIZE[0] / 2.0).abs / 2 + (y + 0.5 - CURSOR_SIZE[1] / 2.0).abs
  return [*color, 255] if depth == 1 || (dot && away < CURSOR_DOT)
  return [*DARK.first(3), 150] if depth == 2

  active ? [*color, CURSOR_FILL] : CLEAR
end

def in_arrow?(x, y, side, down)
  length = Math.hypot(side, down)
  across = x + 0.5 - ARROW_SIZE / 2.0
  below = y + 0.5 - ARROW_SIZE / 2.0
  ahead = (across * side + below * down) / length
  beside = (across * down - below * side).abs / length
  ahead.between?(-0.5, 5.5) ? beside <= 5.5 - ahead : ahead.between?(-5, 0) && beside <= 1.5
end

def arrow_pixel(x, y, side, down)
  return [*ARROW_COLOR, 255] if in_arrow?(x, y, side, down)

  beside(x, y).any? { |place| in_arrow?(*place, side, down) } ? DARK : CLEAR
end

def font_pixel(x, y)
  columns = GLYPHS[y / GLYPH_SIZE[1] * GLYPH_COLUMNS + x / GLYPH_SIZE[0]]
  bits = columns && [columns].pack("H*").bytes[x % GLYPH_SIZE[0]]
  bits && bits[y % GLYPH_SIZE[1]] == 1 ? WHITE : CLEAR
end

write_sprite("solid", *SOLID_SIZE) { WHITE }
write_sprite("font", GLYPH_COLUMNS * GLYPH_SIZE[0], GLYPHS.size.fdiv(GLYPH_COLUMNS).ceil * GLYPH_SIZE[1]) { |x, y| font_pixel(x, y) }
CURSOR_COLORS.each do |kind, color|
  dark = color.map { |value| (value * CURSOR_DARKER).round }
  write_sprite("cursor_#{kind}", *CURSOR_SIZE) { |x, y| cursor_pixel(x, y, color, true, kind == "use") }
  write_sprite("cursor_#{kind}_dark", *CURSOR_SIZE) { |x, y| cursor_pixel(x, y, dark, false, kind == "use") }
end
ARROW_HEIGHTS.each do |height, down|
  ARROW_SIDES.each do |width, side|
    next if side.zero? && down.zero?

    write_sprite(["arrow", height, width].compact.join("_"), ARROW_SIZE, ARROW_SIZE) { |x, y| arrow_pixel(x, y, side, down) }
  end
end

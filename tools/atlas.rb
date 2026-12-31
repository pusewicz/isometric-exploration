# frozen_string_literal: true

require "fileutils"
require "zlib"

SPRITE_DIR = "assets/sprites"
OUTPUT_DIR = "build/atlas"
SMALLEST_WIDTH = 64
GAP = 1
RESERVED_NAMES = %w[PICTURE SIZE].freeze
PNG_HEADER = "\x89PNG\r\n\x1A\n".b
RGBA = [8, 6, 0, 0, 0].freeze

Sprite = Struct.new(:name, :width, :height, :rows, :x, :y)

def paeth(left, up, corner)
  guess = left + up - corner
  [left, up, corner].min_by.with_index { |value, order| [(guess - value).abs, order] }
end

def unfilter(kind, line, above)
  line.each_index do |index|
    left = index < 4 ? 0 : line[index - 4]
    corner = index < 4 ? 0 : above[index - 4]
    guess = case kind
            when 0 then 0
            when 1 then left
            when 2 then above[index]
            when 3 then (left + above[index]) / 2
            when 4 then paeth(left, above[index], corner)
            end
    line[index] = (line[index] + guess) & 255
  end
end

def read_png(path)
  data = File.binread(path)
  abort "#{path} is not a PNG file" unless data.start_with?(PNG_HEADER)
  offset = PNG_HEADER.bytesize
  size = nil
  packed = "".b
  while offset < data.bytesize
    length, type = data.unpack("Na4", offset:)
    body = data.byteslice(offset + 8, length)
    size, format = body.unpack("NN").then { |pair| [pair, body.unpack("x8C5")] } if type == "IHDR"
    abort "#{path} must be a PNG file with 8 bits for each of red, green, blue and alpha, and not interlaced" if type == "IHDR" && format != RGBA
    packed << body if type == "IDAT"
    offset += length + 12
  end
  width, height = size
  raw = Zlib.inflate(packed)
  above = [0] * (width * 4)
  rows = Array.new(height) do |y|
    kind, *line = raw.byteslice(y * (width * 4 + 1), width * 4 + 1).bytes
    above = unfilter(kind, line, above)
  end
  [width, height, rows.map { |row| row.pack("C*") }]
end

def png_file(width, rows)
  chunk = ->(type, data) { [data.bytesize, type, data, Zlib.crc32(type + data)].pack("Na4a*N") }
  [PNG_HEADER, chunk.call("IHDR", [width, rows.size, *RGBA].pack("NNC5")),
   chunk.call("IDAT", Zlib.deflate(rows.map { |row| "\0".b + row }.join, 9)), chunk.call("IEND", "")].join
end

def read_sprites
  Dir["#{SPRITE_DIR}/*.png"].sort.map do |path|
    name = File.basename(path, ".png")
    abort "#{path}: use only small letters, digits and _" unless name.match?(/\A[a-z][a-z0-9_]*\z/)
    Sprite.new(name.upcase, *read_png(path))
  end
end

def pack(sprites, width)
  x = y = shelf = 0
  sprites.sort_by { |sprite| [-sprite.height, -sprite.width, sprite.name] }.each do |sprite|
    if x + sprite.width > width
      x = 0
      y += shelf + GAP
      shelf = 0
    end
    sprite.x = x
    sprite.y = y
    x += sprite.width + GAP
    shelf = [shelf, sprite.height].max
  end
  y + shelf
end

def draw(sprites, width, height)
  rows = Array.new(height) { "\0".b * (width * 4) }
  sprites.each do |sprite|
    sprite.rows.each_with_index { |row, line| rows[sprite.y + line][sprite.x * 4, row.bytesize] = row }
  end
  rows
end

def manifest(sprites, width, height)
  boxes = sprites.map { |sprite| "#{sprite.name} :: Box{{#{sprite.x}, #{sprite.y}}, {#{sprite.width}, #{sprite.height}}}" }
  <<~ODIN
    package atlas

    PICTURE :: #load("atlas.png")
    SIZE :: [2]f32{#{width}, #{height}}

    Box :: struct {
      position: [2]f32,
      size:     [2]f32,
    }

    #{boxes.join("\n")}
  ODIN
end

def number(value)
  "#{value}.0"
end

def blood_manifest(sprites, width, height)
  boxes = sprites.map do |sprite|
    position = "shared.V2 { x: #{number(sprite.x)}, y: #{number(sprite.y)} }"
    size = "shared.V2 { x: #{number(sprite.width)}, y: #{number(sprite.height)} }"
    "pub const #{sprite.name}: Box = Box { position: #{position}, size: #{size} }"
  end
  <<~BLOOD
    namespace atlas

    pub const SIZE: shared.V2 = shared.V2 { x: #{number(width)}, y: #{number(height)} }

    @derive(Copy, Eq, Show)
    pub struct Box {
      pub position: shared.V2 = shared.V2 {}
      pub size: shared.V2 = shared.V2 {}
    }

    #{boxes.join("\n")}
  BLOOD
end

BLOOD_PACKAGE = <<~BLOOD
  Package {
    name: "atlas"
    deps: [Dep { name: "shared" }]
  }
BLOOD

def update(name, data)
  path = "#{OUTPUT_DIR}/#{name}"
  return false if File.exist?(path) && File.binread(path) == data.b

  FileUtils.mkdir_p(OUTPUT_DIR)
  File.binwrite(path, data)
end

sprites = read_sprites
abort "#{SPRITE_DIR} has no sprites" if sprites.empty?
taken = sprites.map(&:name) & RESERVED_NAMES
abort "A sprite cannot have the name #{taken.first.downcase}" if taken.any?
smallest = [SMALLEST_WIDTH, sprites.map(&:width).max].max
width = (smallest..smallest * 4).min_by { |wide| [wide * pack(sprites, wide), wide] }
height = pack(sprites, width)
changed = [update("atlas.png", png_file(width, draw(sprites, width, height))), update("atlas.odin", manifest(sprites, width, height)),
           update("package.blood", BLOOD_PACKAGE), update("atlas.blood", blood_manifest(sprites, width, height))].any?
used = sprites.sum { |sprite| sprite.width * sprite.height }
puts "The atlas has #{sprites.size} sprites in #{width} x #{height} pixels, #{used * 100 / (width * height)} % used" if changed

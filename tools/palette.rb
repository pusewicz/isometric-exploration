# frozen_string_literal: true

require "open3"

OUTPUT = File.expand_path("../src/view/palette_colors.blood", __dir__)
VIEW = File.read(File.expand_path("../src/view/palette.blood", __dir__))
STAGE = File.read(File.expand_path("../src/shared/stage.blood", __dir__))
FIRE_COLORS = STAGE[/FIRE_COLORS: u64 = (\d+)/, 1].to_i
FIXED = 2 * FIRE_COLORS + STAGE[/FLAME_SHADES: u64 = (\d+)/, 1].to_i
FULL = STAGE[/MAX_PALETTE: u64 = (\d+)/, 1].to_i - FIXED
SMALL = VIEW[/SMALL_PALETTE: u64 = (\d+)/, 1].to_i - FIXED
WEIGHTS = [2.0, 4.0, 2.6].freeze
ROUNDS = 14

def histogram(paths)
  counts = Hash.new(0.0)
  paths.each do |path|
    bytes, status = Open3.capture2("magick", path, "-filter", "point", "-resize", "50%", "-depth", "8", "rgb:-", binmode: true)
    abort "Cannot read #{path}" unless status.success?
    bytes.unpack("C*").each_slice(3) { |r, g, b| counts[(r >> 2 << 12) | (g >> 2 << 6) | (b >> 2)] += 1 }
  end
  counts.map { |code, count| [((code >> 12) << 2) + 2, ((code >> 6 & 63) << 2) + 2, ((code & 63) << 2) + 2, count**0.55] }
end

def split(colors, count)
  boxes = [colors]
  while boxes.size < count
    index, axis = boxes.each_with_index.filter_map do |box, at|
      next if box.size < 2
      total = box.sum { |c| c[3] }
      spread = 3.times.map do |i|
        mean = box.sum { |c| c[i] * c[3] } / total
        box.sum { |c| (c[i] - mean)**2 * c[3] } * WEIGHTS[i]
      end
      [spread.max, at, spread.index(spread.max)]
    end.max.last(2)
    box = boxes.delete_at(index).sort_by { |c| c[axis] }
    half = box.sum { |c| c[3] } / 2
    sum = 0.0
    cut = box.index { |c| (sum += c[3]) >= half }.clamp(0, box.size - 2)
    boxes << box[0..cut] << box[(cut + 1)..]
  end
  boxes.map { |box| mean(box) }
end

def mean(box)
  total = box.sum { |c| c[3] }
  3.times.map { |i| box.sum { |c| c[i] * c[3] } / total }
end

def refine(colors, centers)
  ROUNDS.times do
    groups = Array.new(centers.size) { [] }
    colors.each do |color|
      r, g, b = color
      best = 0
      least = Float::INFINITY
      centers.each_with_index do |(x, y, z), index|
        score = (x - r)**2 * WEIGHTS[0] + (y - g)**2 * WEIGHTS[1] + (z - b)**2 * WEIGHTS[2]
        next unless score < least
        least = score
        best = index
      end
      groups[best] << color
    end
    centers = groups.each_with_index.map { |group, index| group.empty? ? centers[index] : mean(group) }
  end
  centers
end

def table(name, colors)
  codes = colors.map { |c| c.map { |v| v.round.clamp(0, 255) } }.sort_by { |r, g, b| r * 0.299 + g * 0.587 + b * 0.114 }
  "pub const #{name}: [u32; #{codes.size}] = [\n#{codes.map { |c| format("  0x%02x%02x%02x,\n", *c) }.join}]\n"
end

colors = histogram(ARGV)
puts "#{colors.size} different colors"
full, small = [FULL, SMALL].map { |count| Thread.new { refine(colors, split(colors, count)) } }.map(&:value)
File.write(OUTPUT, "namespace view\n\n#{table("PALETTE_COLORS", full)}\n#{table("PALETTE_SMALL", small)}")

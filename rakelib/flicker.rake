# frozen_string_literal: true

FLICKER_PLACE = 2
FLICKER_FIRST_TICK = 158
FLICKER_FRAMES = 14
FLICKER_COARSE_FRAMES = 28
FLICKER_SHIFT = (-3..3)
FLICKER_EDGE = 20
FLICKER_DIFFERENCE = 20
FLICKER_LIMIT = 0.6
FLICKER_ROW_STEP = 3

def native_rows(path)
  size = IO.popen(["magick", "identify", "-format", "%w %h", path], &:read).split.map(&:to_i)
  width, height = size
  step = [height / look_lines, 1].max
  text = IO.popen(["magick", path, "-sample", "#{width / step}x#{height / step}!", "-colorspace", "gray", "-depth", "8", "gray:-"], "rb", &:read)
  text.bytes.each_slice(width / step).to_a
end

def look_lines
  { "normal" => 360, "coarse" => 180 }.fetch(ENV.fetch("RESOLUTION", "fine"), 720)
end

def changed_share(before, after, across, down)
  changed = 0
  count = 0
  (FLICKER_EDGE...(before.size - FLICKER_EDGE)).step(FLICKER_ROW_STEP) do |y|
    old_row = before[y]
    new_row = after[y + down]
    x = FLICKER_EDGE
    last = old_row.size - FLICKER_EDGE
    count += last - x
    while x < last
      changed += 1 if (old_row[x] - new_row[x + across]).abs > FLICKER_DIFFERENCE
      x += 1
    end
  end
  100.0 * changed / count
end

desc "Measure the pixels that flicker while the camera moves (MOOD, RESOLUTION)"
task flicker: "build:release" do
  mkdir_p LOOK_DIR, verbose: false
  count = look_lines < 360 ? FLICKER_COARSE_FRAMES : FLICKER_FRAMES
  frames = Array.new(count) do |index|
    path = look_shot("#{LOOK_DIR}/flicker.png", **look_choice, place: FLICKER_PLACE, at: (FLICKER_FIRST_TICK + index + 0.1) / 60.0)
    native_rows(path)
  end
  rm "#{LOOK_DIR}/flicker.png", verbose: false
  moved = frames.each_cons(2).filter_map do |before, after|
    share, across, down = FLICKER_SHIFT.to_a.product(FLICKER_SHIFT.to_a).map { |x, y| [changed_share(before, after, x, y), x, y] }.min
    share unless across.zero? && down.zero?
  end
  abort "The camera moved in only #{moved.size} frames" if moved.size < 3

  middle = moved.sort[moved.size / 2]
  puts format("%.2f %% of the pixels flicker in a moved picture (middle of %d, most %.2f %%)", middle, moved.size, moved.max)
  abort format("The limit is %.2f %%", FLICKER_LIMIT) if middle > FLICKER_LIMIT
end

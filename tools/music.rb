# frozen_string_literal: true

require_relative "synth"

BEAT = 1.0
BARS = 24
BAR_BEATS = 4
LENGTH = (BARS * BAR_BEATS * BEAT * RATE).round
PLUCK_SECONDS = 7.0
PLUCK_FALL = 5.5
PICK_PLACE = 0.17
BODY = [[98, 9, 0.30], [196, 12, 0.22], [392, 10, 0.12], [2300, 3, 0.10]].freeze
ECHO_SECONDS = 0.75
ECHO_BACK = 0.42
REVERB_BACK = 0.86
REVERB_DELAYS = [1789, 2137, 2657, 3163, 3767, 4253, 4909, 5573].freeze

def hertz_of(note) = 440.0 * 2**((note - 69) / 12.0)

def bandpass(samples, hertz, sharpness)
  angle = TAU * hertz / RATE
  alpha = Math.sin(angle) / (2 * sharpness)
  gain = alpha / (1 + alpha)
  first = -2 * Math.cos(angle) / (1 + alpha)
  second = (1 - alpha) / (1 + alpha)
  x1 = x2 = y1 = y2 = 0.0
  samples.map do |sample|
    value = gain * (sample - x2) - first * y1 - second * y2
    x2 = x1
    x1 = sample
    y2 = y1
    y1 = value
  end
end

def twice(samples)
  yield(samples + samples).last(samples.size)
end

def pluck_start(period, bright)
  count = period.ceil + 4
  body = low_pass(low_pass(noise(count * 3), bright), bright * 2).last(count)
  away = (count * PICK_PLACE).round
  body = body.each_with_index.map { |sample, index| sample - body[(index - away) % count] }
  middle = body.sum / count
  body = body.map { |sample| sample - middle }
  peak = body.map(&:abs).max
  body.map { |sample| sample / peak }
end

def semitones(move, t)
  case move
  when :bend then -1.0 * (1 - ((t - 0.10) / 0.35).clamp(0, 1))
  when :fall then -2.0 * ((t - 0.9) / 0.5).clamp(0, 1)
  when :slide then -2.0 * (1 - (t / 0.22).clamp(0, 1))
  else 0.0
  end + (t > 0.6 && move ? 0.12 * Math.sin(TAU * 4.6 * t) * [(t - 0.6), 1].min : 0.0)
end

def pluck(note, seconds: PLUCK_SECONDS, bright: 2600, move: nil)
  hertz = hertz_of(note)
  longest = RATE / hertz * 1.2
  line = pluck_start(RATE / hertz, bright)
  start = line.size
  count = (seconds * RATE).round
  soft = 0.32
  fall = PLUCK_FALL * Math.sqrt(110 / hertz).clamp(0.5, 1.3)
  loss = 0.001**(1 / (hertz * fall))
  period = RATE / hertz - soft
  before = 0.0
  index = start
  finish = start + count
  while index < finish
    period = RATE / (hertz * 2**(semitones(move, (index - start).fdiv(RATE)) / 12)) - soft if move && (index % 32).zero?
    place = index - [period, longest].min
    whole = place.floor
    part = place - whole
    a = whole.positive? ? line[whole - 1] : 0.0
    b = line[whole]
    c = line[whole + 1]
    d = line[whole + 2] || 0.0
    value = b + 0.5 * part * (c - a + part * (2 * a - 5 * b + 4 * c - d + part * (3 * (b - c) + d - a)))
    line << loss * ((1 - soft) * value + soft * before)
    before = value
    index += 1
  end
  line.shift(start)
  last = RATE / 2
  last.times { |step| line[-1 - step] *= step.fdiv(last) }
  line
end

PLUCKS = {}

def guitar(track, bar, beat, note, gain, move: nil, bright: 2600)
  PLUCKS[[note, move, bright]] ||= pluck(note, move: move, bright: bright)
  late = RANDOM.rand(0.0..0.018)
  add(track, (bar * BAR_BEATS + beat) * BEAT + late, PLUCKS[[note, move, bright]], gain * RANDOM.rand(0.9..1.05), around: true)
end

def echo(samples)
  twice(samples) do |input|
    delay = (ECHO_SECONDS * RATE).round
    out = Array.new(input.size, 0.0)
    value = 0.0
    input.each_index do |index|
      next if index < delay

      value += (input[index - delay] + out[index - delay] * ECHO_BACK - value) * 0.22
      out[index] = value
    end
    out
  end
end

def reverb(samples)
  size = REVERB_DELAYS.size
  lines = REVERB_DELAYS.map { |delay| Array.new(delay, 0.0) }
  softs = Array.new(size, 0.0)
  left = []
  right = []
  (samples + samples).each_with_index do |sample, index|
    sum = 0.0
    sides = [0.0, 0.0]
    size.times do |line|
      delay = REVERB_DELAYS[line]
      softs[line] += (lines[line][index % delay] - softs[line]) * 0.24
      sum += softs[line]
      sides[line % 2] += softs[line]
    end
    size.times { |line| lines[line][index % REVERB_DELAYS[line]] = sample + (softs[line] - sum * 2 / size) * REVERB_BACK }
    next if index < samples.size

    left << sides[0]
    right << sides[1]
  end
  [left, right]
end

def whole_cycles(hertz) = (hertz * LENGTH / RATE).round.fdiv(LENGTH)

def drone(notes, side)
  parts = notes.flat_map { |note, gain| [[whole_cycles(hertz_of(note) - 0.06), gain], [whole_cycles(hertz_of(note) + 0.09), gain]] }
  Array.new(LENGTH) do |index|
    swell = 0.7 + 0.3 * Math.sin(TAU * (3 * index.fdiv(LENGTH) + side * 0.25))
    parts.sum { |cycles, gain| wave = Math.sin(TAU * cycles * index + side); gain * (wave + 0.25 * wave * wave * wave) } * swell
  end
end

def groan(hertz, seconds)
  count = (seconds * RATE).round
  Array.new(count) do |index|
    t = index.fdiv(RATE)
    shape = Math.sin(Math::PI * index / count)**2
    [[1, 1.0], [2.76, 0.45], [5.4, 0.18]].sum { |part, gain| gain * Math.sin(TAU * hertz * part * t + 0.8 * Math.sin(TAU * 0.7 * part * t)) } * shape
  end
end

QUESTION = [[0, 38, 0.95], [0.5, 45, 0.5], [1, 50, 0.55], [1.5, 53, 0.6], [2, 57, 0.75], [3, 55, 0.5]].freeze
ANSWER = [[0, 53, 0.65], [0.5, 52, 0.5], [1, 50, 0.7], [2.5, 45, 0.4]].freeze
SCORE = {
  0 => QUESTION,
  1 => ANSWER,
  2 => [[0, 38, 0.8], [1, 57, 0.6], [1.5, 60, 0.75, :bend], [3, 57, 0.5]],
  3 => [[0.5, 55, 0.5], [1, 53, 0.6, :slide]],
  4 => [[0, 34, 0.9], [0.5, 46, 0.45], [1, 50, 0.5], [1.5, 53, 0.6], [2, 58, 0.7], [3, 57, 0.5]],
  5 => [[0, 55, 0.6], [1, 53, 0.5], [1.5, 50, 0.6]],
  6 => [[0, 33, 0.9], [0.5, 45, 0.45], [1, 52, 0.5], [2, 55, 0.6, :bend]],
  7 => [[1, 49, 0.35], [2, 50, 0.6]],
  8 => [[0, 38, 0.8], [2, 62, 0.7, :slide]],
  9 => [[0, 60, 0.55], [1, 57, 0.6, :fall]],
  10 => [[0, 43, 0.75], [0.5, 50, 0.4], [1, 55, 0.5], [2, 58, 0.65, :bend]],
  11 => [[0, 57, 0.5], [0.5, 55, 0.45], [1, 53, 0.6]],
  12 => [[0, 39, 0.8], [0.5, 46, 0.4], [1, 51, 0.5], [2, 55, 0.6], [3, 58, 0.5]],
  13 => [[0, 57, 0.65, :slide], [2, 53, 0.4]],
  14 => [[0, 38, 0.8], [1, 45, 0.4], [2, 50, 0.45]],
  16 => QUESTION,
  17 => [[0, 60, 0.6], [0.5, 57, 0.5], [1, 53, 0.6, :slide], [3, 50, 0.4]],
  18 => [[0, 34, 0.85], [0.5, 46, 0.4], [1, 53, 0.5], [2, 57, 0.65, :bend]],
  19 => [[0, 55, 0.5], [1, 53, 0.55]],
  20 => [[0, 43, 0.75], [0.5, 50, 0.4], [1, 58, 0.6], [2, 57, 0.5], [3, 55, 0.45]],
  21 => [[0, 33, 0.8], [0.5, 45, 0.4], [1, 52, 0.55, :slide], [2.5, 49, 0.4]],
  22 => [[0, 38, 0.9], [0.5, 45, 0.45], [1, 50, 0.6], [2, 53, 0.35]]
}.freeze

dry = silence(LENGTH.fdiv(RATE))
SCORE.each do |bar, notes|
  notes.each { |beat, note, gain, move| guitar(dry, bar, beat, note, gain, move: move, bright: note < 45 ? 1700 : 2600) }
end
body = BODY.map { |hertz, sharpness, gain| [twice(dry) { |input| bandpass(input, hertz, sharpness) }, gain * 4] }
dry = dry.each_index.map { |index| dry[index] * 0.8 + body.sum { |samples, gain| samples[index] * gain } }
tape = echo(dry)

far = silence(LENGTH.fdiv(RATE))
[1, 5, 9, 11, 13, 15, 17, 21].each do |bar|
  [[0, 1.0], [1.5, 0.45], [2, 0.7]].each do |beat, gain|
    hand = ring(0.8, [[82, 1.0, 0.16], [131, 0.5, 0.07], [214, 0.2, 0.04]])
    add(far, (bar * BAR_BEATS + beat) * BEAT, hand, gain * 0.5, around: true)
    add(far, (bar * BAR_BEATS + beat) * BEAT, burst(0.06, 0.012, 900, 150), gain * 0.7, around: true)
  end
end
[[3, 146.8], [7, 110], [14, 155.6], [15, 220], [22, 130.8]].each do |bar, hertz|
  add(far, bar * BAR_BEATS * BEAT, groan(hertz, 9), 0.025, around: true)
end

send = dry.each_index.map { |index| dry[index] * 0.10 + tape[index] * 0.16 + far[index] * 0.45 }
left_far, right_far = reverb(send)
floor = [[26, 0.022], [38, 0.036], [45, 0.018]]
left_floor = drone(floor, 0)
right_floor = drone(floor, 1)
left = dry.each_index.map { |index| dry[index] * 0.62 + tape[index] * 0.12 + far[index] * 0.25 + left_far[index] * 0.5 + left_floor[index] }
right = dry.each_index.map { |index| dry[index] * 0.52 + tape[index] * 0.34 + far[index] * 0.3 + right_far[index] * 0.5 + right_floor[index] }
save_stereo("music", left, right, 0.7)

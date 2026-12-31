# frozen_string_literal: true

require_relative "synth"

PLUCK_SECONDS = 7.0
PLUCK_FALL = 5.5
PICK_PLACE = 0.17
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

def echo(samples, seconds)
  twice(samples) do |input|
    delay = (seconds * RATE).round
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

def groan(hertz, seconds)
  count = (seconds * RATE).round
  Array.new(count) do |index|
    t = index.fdiv(RATE)
    shape = Math.sin(Math::PI * index / count)**2
    [[1, 1.0], [2.76, 0.45], [5.4, 0.18]].sum { |part, gain| gain * Math.sin(TAU * hertz * part * t + 0.8 * Math.sin(TAU * 0.7 * part * t)) } * shape
  end
end

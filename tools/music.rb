# frozen_string_literal: true

require_relative "strings"

BEAT = 1.0
BARS = 24
BAR_BEATS = 4
LENGTH = (BARS * BAR_BEATS * BEAT * RATE).round
BODY = [[98, 9, 0.30], [196, 12, 0.22], [392, 10, 0.12], [2300, 3, 0.10]].freeze
ECHO_SECONDS = 0.75

PLUCKS = {}

def guitar(track, bar, beat, note, gain, move: nil, bright: 2600)
  PLUCKS[[note, move, bright]] ||= pluck(note, move: move, bright: bright)
  late = RANDOM.rand(0.0..0.018)
  add(track, (bar * BAR_BEATS + beat) * BEAT + late, PLUCKS[[note, move, bright]], gain * RANDOM.rand(0.9..1.05), around: true)
end

def whole_cycles(hertz) = (hertz * LENGTH / RATE).round.fdiv(LENGTH)

def drone(notes, side)
  parts = notes.flat_map { |note, gain| [[whole_cycles(hertz_of(note) - 0.06), gain], [whole_cycles(hertz_of(note) + 0.09), gain]] }
  Array.new(LENGTH) do |index|
    swell = 0.7 + 0.3 * Math.sin(TAU * (3 * index.fdiv(LENGTH) + side * 0.25))
    parts.sum { |cycles, gain| wave = Math.sin(TAU * cycles * index + side); gain * (wave + 0.25 * wave * wave * wave) } * swell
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
tape = echo(dry, ECHO_SECONDS)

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

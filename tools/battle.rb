# frozen_string_literal: true

require_relative "strings"

BEAT = 0.5
BARS = 24
BAR_BEATS = 4
LENGTH = (BARS * BAR_BEATS * BEAT * RATE).round
ECHO_SECONDS = BEAT * 0.75

def drum(seconds, hertz, drop, fall, skin)
  phase = 0.0
  body = Array.new((seconds * RATE).round) do |index|
    t = index.fdiv(RATE)
    phase += hertz * (1 + drop * Math.exp(-t / 0.03)) / RATE
    wave = Math.sin(TAU * phase) + 0.35 * Math.sin(TAU * phase * 1.59) * Math.exp(-t / (fall * 0.4))
    wave * Math.exp(-t / fall) * [index / 50.0, 1].min
  end
  add(body, 0, burst(0.08, 0.010, 1800, 120), skin)
  body.map { |sample| Math.tanh(sample * 1.5) }
end

def plate(seconds, hertz, fall)
  parts = [[1, 1.0, 1.0], [1.47, 0.7, 0.8], [2.09, 0.8, 0.6], [2.83, 0.5, 0.45], [4.17, 0.4, 0.25], [5.93, 0.3, 0.15]]
  body = ring(seconds, parts.map { |multiple, gain, part| [hertz * multiple, gain, fall * part] })
  add(body, 0, burst(0.05, 0.006, 5000, 900), 1.2)
  last = body.size / 4
  last.times { |step| body[-1 - step] *= step.fdiv(last) }
  body
end

def muted(note, fall)
  line = pluck(note, seconds: 0.6, bright: 3200)
  line.each_with_index.map { |sample, index| Math.tanh(sample * 1.6) * Math.exp(-index / (fall * RATE)) }
end

def bowed(notes, seconds, rise)
  count = (seconds * RATE).round
  sum = Array.new(count, 0.0)
  notes.each do |note|
    [-0.07, 0.05].each do |off|
      step = hertz_of(note + off) / RATE
      phase = RANDOM.rand
      count.times do |index|
        phase += step
        phase -= 1 if phase >= 1
        sum[index] += 2 * phase - 1
      end
    end
  end
  body = high_pass(low_pass(low_pass(sum, 900), 900), 60)
  body.each_with_index.map do |sample, index|
    t = index.fdiv(RATE)
    shake = 0.85 + 0.15 * Math.sin(TAU * 8 * t)
    sample * shake * [t / rise, 1].min * [(seconds - t) / 0.12, 1].min / notes.size
  end
end

LEFT = silence(LENGTH.fdiv(RATE))
RIGHT = silence(LENGTH.fdiv(RATE))
SEND = silence(LENGTH.fdiv(RATE))

def play(bar, beat, samples, gain, side: 0.0, far: 0.2, late: 0.006)
  at = (bar * BAR_BEATS + beat) * BEAT + RANDOM.rand(0.0..late)
  gain *= RANDOM.rand(0.92..1.04)
  add(LEFT, at, samples, gain * Math.sqrt((1 - side) / 2), around: true)
  add(RIGHT, at, samples, gain * Math.sqrt((1 + side) / 2), around: true)
  add(SEND, at, samples, gain * far, around: true)
end

DEEP = drum(1.2, 49, 0.9, 0.34, 0.5)
MIDDLE = drum(0.7, 118, 0.5, 0.16, 0.6)
HIGH = drum(0.4, 236, 0.35, 0.07, 0.8)
HULL = plate(1.8, 311, 0.5)
CHAIN = plate(0.5, 1270, 0.09)

DEEP_BEATS = [[[0, 1.0], [1.5, 0.75], [3, 0.85]], [[0, 1.0], [1.5, 0.7], [2.5, 0.6], [3, 0.9]]].freeze
MIDDLE_BEATS = [[[0.75, 0.4], [1, 0.75], [2, 0.8], [2.25, 0.35], [3.5, 0.6]], [[1, 0.75], [1.75, 0.4], [2, 0.8], [3.25, 0.5], [3.5, 0.65], [3.75, 0.75]]].freeze
CALM_BARS = (16..18)
ROOTS = [38, 38, 38, 38, 38, 38, 34, 33, 38, 38, 34, 34, 31, 31, 33, 33, 38, 38, 38, 38, 34, 31, 33, 33].freeze
RIFF = [0, 0, 12, 0, 0, 1, 0, 3].freeze
RIFF_GAINS = [1.0, 0.5, 0.7, 0.5, 0.85, 0.8, 0.5, 0.8].freeze
LEAD = {
  8 => [[0, 50, 0.7], [1, 53, 0.7], [2, 57, 0.85, :bend]],
  9 => [[1, 55, 0.7], [2, 53, 0.7, :slide]],
  10 => [[0, 58, 0.85, :bend], [2, 57, 0.7]],
  11 => [[0, 53, 0.7], [2, 50, 0.6]],
  12 => [[0, 55, 0.75], [1, 58, 0.75], [2, 62, 0.9, :bend]],
  13 => [[1, 60, 0.75], [2, 58, 0.7, :slide]],
  14 => [[0, 57, 0.85], [2, 61, 0.85, :bend]],
  15 => [[0, 57, 0.7], [1, 55, 0.6], [2, 52, 0.7, :fall]],
  20 => [[0, 62, 0.85, :bend], [2, 58, 0.7]],
  21 => [[0, 58, 0.75], [2, 55, 0.7]],
  22 => [[0, 57, 0.85, :slide], [2, 52, 0.7]],
  23 => [[0, 49, 0.85, :bend]]
}.freeze
STABS = { 3 => [50, 51], 7 => [45, 49, 52], 15 => [45, 49, 55], 19 => [50, 51, 57], 23 => [45, 49, 52, 58] }.freeze

mutes = Hash.new { |known, note| known[note] = muted(note, 0.13) }
leads = {}
BARS.times do |bar|
  DEEP_BEATS[bar % 2].each { |beat, gain| play(bar, beat, DEEP, gain * 0.50, far: 0.12) }
  MIDDLE_BEATS[bar % 2].each { |beat, gain| play(bar, beat, MIDDLE, gain * 0.62, side: -0.35, far: 0.22) } unless bar.zero? || CALM_BARS.include?(bar)
  16.times do |step|
    next if step % 4 == 0 || (bar < 4 && step.even?) || RANDOM.rand < 0.12

    play(bar, step * 0.25, HIGH, [0, 0.24, 0.46, 0.30][step % 4] * (bar % 4 == 3 && step > 11 ? 2.0 : 1.0), side: 0.45, far: 0.2)
  end
  play(bar, 2, HULL, 0.30, side: 0.3, far: 0.5) if bar % 4 == 1 || bar % 8 == 7
  [1, 3].each { |beat| play(bar, beat, CHAIN, 0.17, side: -0.6, far: 0.35) } if bar >= 8
  RIFF.each_with_index do |move, index|
    note = ROOTS[bar] + (move == 1 && ROOTS[bar] == 33 ? 4 : move)
    play(bar, index * 0.5, mutes[note], RIFF_GAINS[index] * (CALM_BARS.include?(bar) ? 0.45 : 0.90), side: -0.15, far: 0.08)
  end
  (LEAD[bar] || []).each do |beat, note, gain, move|
    leads[[note, move]] ||= pluck(note, seconds: 2.2, bright: 2600, move: move)
    play(bar, beat, leads[[note, move]], gain * 0.95, side: 0.2, far: 0.5)
  end
  play(bar, 0, bowed([ROOTS[bar], ROOTS[bar] + 7], BAR_BEATS * BEAT + 0.1, 0.25), 0.10, side: 0.1, far: 0.15, late: 0)
  play(bar, 0, bowed(STABS[bar], BAR_BEATS * BEAT, 1.6), 0.55, side: -0.1, far: 0.6, late: 0) if STABS[bar]
end

tape = echo(SEND, ECHO_SECONDS)
left_far, right_far = reverb(SEND.each_index.map { |index| SEND[index] * 0.16 + tape[index] * 0.05 })
finish = lambda do |near, far|
  near.each_index.map { |index| Math.tanh((near[index] + far[index] * 0.55) * 0.9) }
end
save_stereo("battle", finish.call(LEFT, left_far), finish.call(RIGHT, right_far), 0.75, step: 8)

alarm = silence(3.2)
add(alarm, 0, DEEP, 0.6)
add(alarm, 0, plate(3.0, 207, 0.9), 0.45)
add(alarm, 0, bowed([50, 51, 57, 62], 2.4, 0.03).each_with_index.map { |sample, index| sample * Math.exp(-index / (0.7 * RATE)) }, 1.3)
add(alarm, 0.25, MIDDLE, 0.6)
add(alarm, 0.5, DEEP, 0.6)
add(alarm, 0.5, MIDDLE, 0.8)
save("alarm", alarm.map { |sample| Math.tanh(sample * 0.9) }, 0.8)

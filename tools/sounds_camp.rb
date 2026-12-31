# frozen_string_literal: true

require "etc"
require "zlib"
require_relative "synth"


def curve(seconds, points)
  part = 0
  Array.new((seconds * RATE).round) do |index|
    t = index.fdiv(RATE)
    part += 1 while part < points.size - 2 && t >= points[part + 1][0]
    (from, first), (to, last) = points[part], points[part + 1]
    place = ((t - from) / (to - from)).clamp(0.0, 1.0)
    first + (last - first) * (0.5 - 0.5 * Math.cos(Math::PI * place))
  end
end

def shape(samples, gains) = samples.each_with_index.map { |sample, index| sample * gains[index] }

def swell(seconds, turns, phase, low, high)
  Array.new((seconds * RATE).round) do |index|
    low + (high - low) * (0.5 + 0.5 * Math.sin(TAU * (turns * index.fdiv(RATE) / seconds + phase)))
  end
end

def circular(samples) = yield(samples + samples).last(samples.size)

def resonate(samples, hertz, sharpness, low: false)
  moving = hertz.is_a?(Array)
  damping = 1.0 / sharpness
  first = second = 0.0
  a1 = a2 = a3 = 0.0
  samples.each_with_index.map do |sample, index|
    if index.zero? || (moving && index % 8 == 0)
      value = moving ? hertz[index % hertz.size] : hertz
      warp = Math.tan(Math::PI * value.clamp(10, RATE * 0.45) / RATE)
      a1 = 1 / (1 + warp * (warp + damping))
      a2 = warp * a1
      a3 = warp * a2
    end
    rest = sample - second
    band = a1 * first + a2 * rest
    deep = second + a2 * first + a3 * rest
    first = 2 * band - first
    second = 2 * deep - second
    low ? deep : band * damping
  end
end

def voice(hertz, partials)
  phase = 0.0
  hertz.map do |value|
    phase += value / RATE
    partials.sum { |multiple, gain| value * multiple < 16_000 ? Math.sin(TAU * phase * multiple) * gain : 0.0 }
  end
end

ROOM_LINES = [1433, 1601, 1867, 2053, 2251, 2399, 2617, 2797].freeze
ROOM_SPREAD = [241, 557, 797].freeze

def spread(samples, delay, amount)
  line = Array.new(delay, 0.0)
  samples.each_with_index.map do |sample, index|
    place = index % delay
    old = line[place]
    value = sample + old * amount
    line[place] = value
    old - value * amount
  end
end

def room(samples, fall, size: 1.0, bright: 4000, around: false, right: false)
  return circular(samples) { |twice| room(twice, fall, size:, bright:, right:) } if around

  input = high_pass(samples, 70)
  ROOM_SPREAD.each { |delay| input = spread(input, (delay * size).round, 0.6) }
  delays = ROOM_LINES.map { |delay| (delay * size).round }
  gains = delays.map { |delay| 10**(-3.0 * delay / RATE / fall) }
  signs = Array.new(8) { |line| (right ? line / 2 : line).even? ? 1 : -1 }
  lines = delays.map { |delay| Array.new(delay + 16, 0.0) }
  sizes = lines.map(&:size)
  damp = 1 - Math.exp(-TAU * bright / RATE)
  soft = Array.new(8, 0.0)
  reach = Array.new(8, 0)
  parts = Array.new(8, 0.0)
  input.each_with_index.map do |sample, index|
    if index % 16 == 0
      line = 0
      while line < 8
        offset = delays[line] + 6 * Math.sin(TAU * (index.fdiv(RATE) * (3 + line) / 8 + line * 0.13))
        reach[line] = offset.floor
        parts[line] = offset - reach[line]
        line += 1
      end
    end
    sum = out = 0.0
    line = 0
    while line < 8
      place = index - reach[line]
      buffer = lines[line]
      length = sizes[line]
      near = buffer[place % length]
      value = near + (buffer[(place - 1) % length] - near) * parts[line]
      value = soft[line] += (value - soft[line]) * damp
      sum += value
      out += value * signs[line]
      line += 1
    end
    sum *= 0.25
    line = 0
    while line < 8
      lines[line][index % sizes[line]] = sample + (soft[line] - sum) * gains[line]
      line += 1
    end
    out * 0.35
  end
end

def mix(*layers) = layers.first.each_index.map { |index| layers.sum { |layer| layer[index] || 0.0 } }

def loud(samples, gain) = samples.map { |sample| sample * gain }

RubyVM::YJIT.enable

SOUNDS = {}

def sound(name, seconds, level, loop: false, stereo: false, &make) = SOUNDS[name] = { seconds:, level:, loop:, stereo:, make: }

STEPS = { "D" => 0, "E" => 2, "F#" => 4, "A" => 7, "B" => 9 }.freeze

DEEP_SONG = %w[D5 F#5 E5 B5 A5].freeze

def pitch(name) = 587.33 * 2**(STEPS.fetch(name[0..-2]) / 12.0 + name[-1].to_i - 5)

def whistle(hertz, seconds, gains, breath)
  body = voice(hertz, [[1, 1.0], [2, 0.13], [3, 0.07], [4, 0.015]])
  air = noise((seconds * RATE).round)
  tuned = resonate(air, hertz, 14)
  over = resonate(air, hertz.map { |value| value * 2 }, 10)
  open = high_pass(low_pass(low_pass(air, 5000), 5000), 900)
  shape(body.each_index.map { |index| body[index] + (tuned[index] * 2.6 + over[index] * 0.8 + open[index] * 0.16) * breath }, gains)
end

VOWELS = {
  "a" => [730, 1150, 2500], "e" => [480, 1850, 2550], "i" => [300, 2200, 2950],
  "o" => [500, 880, 2450], "u" => [330, 800, 2300], "m" => [250, 950, 2100]
}.freeze

def formants(samples, vowels, sharpness, gains: [1.0, 0.6, 0.3])
  seconds = samples.size.fdiv(RATE)
  layers = gains.each_with_index.map do |gain, index|
    path = curve(seconds, vowels.map { |at, vowel| [at, VOWELS.fetch(vowel)[index]] })
    loud(resonate(samples, path, sharpness * (1 + index * 0.4)), gain)
  end
  mix(*layers)
end

def speaker(samples, low: 420, high: 2900, drive: 1.6)
  peak = samples.map(&:abs).max
  circular(samples) do |twice|
    body = high_pass(high_pass(twice, low), low)
    body = body.map { |sample| Math.tanh(sample / peak * drive * 2) }
    horn = resonate(body, 1150, 1.8)
    nose = resonate(body, 2050, 3.0)
    body = body.each_index.map { |index| body[index] * 0.6 + horn[index] * 0.7 + nose[index] * 0.3 }
    high_pass(low_pass(low_pass(low_pass(body, high), high), high * 1.4), low * 0.7)
  end
end

def static(seconds, crackles)
  hiss = noise((seconds * RATE).round)
  bed = circular(hiss) { |twice| high_pass(low_pass(low_pass(twice, 3400), 3400), 500) }
  bed = shape(bed, swell(seconds, 1, RANDOM.rand, 0.7, 1.0))
  bed = shape(bed, swell(seconds, 3, RANDOM.rand, 0.75, 1.0))
  crackles.times do
    hertz = RANDOM.rand(1200..4200)
    add(bed, RANDOM.rand(0.0..seconds), burst(0.02, RANDOM.rand(0.0006..0.0025), hertz, hertz * 0.3), RANDOM.rand(0.1..1.1)**2, around: true)
  end
  bed
end

sound("cat_meow", 0.8, 0.5) do
  path = curve(0.8, [[0, 430], [0.18, 640], [0.36, 690], [0.8, 430]])
  path = path.each_with_index.map { |hertz, index| hertz * (1 + 0.008 * Math.sin(TAU * 7 * index / RATE)) }
  throat = voice(path, (1..16).map { |multiple| [multiple, 1.0 / multiple**1.1] })
  air = noise(throat.size)
  throat = throat.each_index.map { |index| throat[index] + air[index] * 0.12 }
  first = resonate(throat, curve(0.8, [[0, 420], [0.12, 650], [0.34, 1150], [0.8, 560]]), 2.5)
  second = resonate(throat, curve(0.8, [[0, 1500], [0.14, 2600], [0.36, 2000], [0.8, 1100]]), 4)
  body = throat.each_index.map { |index| throat[index] * 0.10 + first[index] * 0.8 + second[index] * 0.55 }
  body = low_pass(body, 6000)
  body = shape(body, curve(0.8, [[0, 0], [0.10, 0.45], [0.30, 1], [0.48, 0.7], [0.76, 0], [0.8, 0]]))
  mix(body, loud(room(body, 0.25, size: 0.4, bright: 3000), 0.15)).then { |out| shape(out, curve(0.8, [[0, 1], [0.7, 1], [0.79, 0], [0.8, 0]])) }
end

sound("cat_purr", 3, 0.6, loop: true) do
  out = silence(3)
  [[0.0, 1.62, 25.5, 1.0, 1.0], [1.68, 1.26, 28.0, 0.62, 1.25]].each do |start, seconds, rate, gain, bright|
    count = (seconds * rate).floor
    count.times do |index|
      place = index.fdiv(count - 1)
      level = gain * (0.25 + 0.75 * Math.sin(Math::PI * place)**0.7)
      at = start + index / rate + RANDOM.rand(0.0..0.003)
      thump = ring(0.09, [[88 * bright, 0.7, 0.014], [172 * bright, 0.5, 0.010], [335 * bright, 0.22, 0.006]])
      add(out, at, thump, level * RANDOM.rand(0.8..1.0), around: true)
      add(out, at, burst(0.05, 0.009, 850 * bright, 120), level * RANDOM.rand(0.8..1.3), around: true)
    end
  end
  air = circular(noise(3 * RATE)) { |twice| resonate(twice, 520, 0.8) }
  breath = curve(3, [[0, 0.1], [0.8, 1], [1.62, 0.1], [2.3, 0.8], [3, 0.1]])
  mix(circular(out) { |twice| high_pass(low_pass(twice, 1300), 55) }, loud(shape(air, breath), 0.05))
end

sound("radio_static", 5, 0.5, loop: true) do
  bed = static(5, 90)
  whine = swell(5, 2, 0.3, 940, 1080)
  turns = whine.sum / RATE
  whine = whine.map { |hertz| hertz * turns.round / turns }
  tone = shape(voice(whine, [[1, 1.0]]), swell(5, 1, 0.1, 0.0, 0.05))
  hum = voice(Array.new(5 * RATE, 100.0), [[1, 0.3], [2, 0.5], [3, 0.25], [6, 0.1]])
  mix(bed, tone, loud(hum, 0.03))
end

def speech(seconds, base)
  syllables = []
  at = 0.0
  while at < seconds - 0.12
    length = [RANDOM.rand(0.11..0.24), seconds - at].min
    syllables << [at, length, VOWELS.keys.first(5).sample(random: RANDOM), RANDOM.rand(0.55..1.0)]
    at += length
  end
  gains = [[0, 0]]
  vowels = [[0, "m"]]
  tune = [[0, base * 1.08]]
  syllables.each do |start, length, vowel, level|
    gains << [start + length * 0.35, level] << [start + length * 0.92, level * RANDOM.rand(0.08..0.35)]
    vowels << [start + length * 0.4, vowel]
    tune << [start + length * 0.4, base * (1.16 - 0.30 * start / seconds) * RANDOM.rand(0.93..1.09)]
  end
  gains[-1] = [seconds, 0]
  vowels << [seconds, "m"]
  tune << [seconds, base * 0.78]
  throat = voice(curve(seconds, tune), (1..26).map { |multiple| [multiple, 1.0 / multiple**0.9] })
  air = noise(throat.size)
  body = formants(throat.each_index.map { |index| throat[index] + air[index] * 0.10 }, vowels, 5)
  body = shape(body, curve(seconds, gains))
  syllables.each do |start, _length, _vowel, level|
    next if RANDOM.rand < 0.45

    hiss = resonate(noise((0.07 * RATE).round), RANDOM.rand(1700..3200), 1.6)
    add(body, start, shape(hiss, curve(0.07, [[0, 0], [0.03, 1], [0.07, 0]])), level * 0.35)
  end
  body
end

sound("radio_voice", 8, 0.6, loop: true) do
  talk = silence(8)
  [[0.3, 1.9], [2.6, 1.2], [4.3, 2.4], [7.0, 0.7]].each { |at, seconds| add(talk, at, speech(seconds, 118), 1.0, around: true) }
  talk = circular(talk) { |twice| low_pass(twice, 1500) }
  heard = shape(speaker(talk), swell(8, 3, 0.2, 0.7, 1.0))
  mix(heard, loud(static(8, 110), 0.20))
end

sound("radio_tune", 10, 0.4, loop: true) do
  song = silence(10)
  DEEP_SONG.each_with_index do |name, index|
    seconds = index == 4 ? 2.6 : 1.7
    hertz = curve(seconds, [[0, pitch(name) * 0.997], [0.2, pitch(name)], [seconds, pitch(name)]])
    hertz = hertz.each_with_index.map { |value, place| value * (1 + 0.003 * Math.sin(TAU * 4.8 * place / RATE)) }
    gains = curve(seconds, [[0, 0], [0.14, 1], [seconds * 0.55, 0.75], [seconds, 0]])
    add(song, 0.6 + index * 1.3, whistle(hertz, seconds, gains, 0.35), 1.0, around: true)
    add(song, 0.6 + index * 1.3, shape(voice(hertz.map { |value| value / 2 }, [[1, 0.5], [2, 0.2], [3, 0.2]]), gains), 0.5, around: true)
  end
  song = mix(song, loud(room(song, 1.6, bright: 2500, around: true), 0.35))
  mix(shape(speaker(song, drive: 0.8), swell(10, 4, 0.3, 0.75, 1.0)), loud(static(10, 110), 0.17))
end

sound("hum", 12, 0.5, loop: true) do
  deep = [[55.0, 1, 0.1, 0.5], [55.25, 2, 0.6, 0.45], [82.5, 1, 0.4, 0.3], [110.25, 3, 0.2, 0.22], [164.75, 2, 0.8, 0.10], [220.5, 1, 0.7, 0.05]].map do |hertz, turns, phase, gain|
    shape(voice(Array.new(12 * RATE, hertz), [[1, 1.0], [2, 0.2]]), swell(12, turns, phase, gain * 0.35, gain))
  end
  breath = circular(noise(12 * RATE)) { |twice| resonate(twice, 330.0, 9) }
  breath = shape(breath, swell(12, 2, 0.5, 0.0, 0.5))
  mix(*deep, breath)
end

sound("ghost_laugh", 7, 0.6) do
  out = silence(7)
  runs = [[0.05, 7, 0.21, 250, "a"], [1.75, 9, 0.17, 300, "a"], [3.75, 6, 0.15, 385, "i"], [4.95, 6, 0.25, 235, "a"]]
  runs.each do |start, count, step, base, vowel|
    count.times do |index|
      place = index.fdiv(count)
      seconds = step * 0.98
      top = base * (1.12 - 0.30 * place) * RANDOM.rand(0.96..1.05)
      path = curve(seconds, [[0, top * 0.92], [seconds * 0.35, top * 1.08], [seconds, top * 0.80]])
      path = path.each_with_index.map { |hertz, at| hertz * (1 + 0.015 * Math.sin(TAU * 11 * at / RATE)) }
      throat = voice(path, (1..18).map { |multiple| [multiple, 1.0 / multiple**0.85] })
      throat = shape(throat, curve(seconds, [[0, 0], [seconds * 0.22, 0.1], [seconds * 0.38, 1], [seconds * 0.7, 0.7], [seconds, 0]]))
      air = shape(noise(throat.size), curve(seconds, [[0, 0], [seconds * 0.12, 0.42], [seconds * 0.40, 0.09], [seconds, 0]]))
      add(out, start + index * step, formants(mix(throat, air), [[0, vowel], [seconds, vowel == "a" ? "o" : "e"]], 5), 1.0 - 0.35 * place)
    end
  end
  [[1.55, 0.2], [3.32, 0.42], [4.68, 0.26]].each do |start, seconds|
    gasp = resonate(noise((seconds * RATE).round), curve(seconds, [[0, 900], [seconds, 1900]]), 5)
    add(out, start, shape(gasp, curve(seconds, [[0, 0], [seconds * 0.7, 1], [seconds, 0]])), 0.35)
  end
  far = room(out, 1.7, size: 1.3, bright: 3200)
  shape(mix(loud(low_pass(out, 6500), 0.8), loud(far, 0.4)), curve(7, [[0, 1], [6.5, 1], [7, 0]]))
end

sound("siren", 2.4, 0.6, loop: true) do
  out = silence(2.4)
  2.times do |turn|
    seconds = 1.2
    hertz = curve(seconds, [[0, 262], [0.10, 392], [0.62, 415], [0.95, 300], [1.2, 262]])
    gains = curve(seconds, [[0, 0], [0.05, 1], [0.72, 0.9], [0.98, 0.05], [1.2, 0]])
    horn = shape(voice(hertz, (1..18).map { |multiple| [multiple, (multiple.odd? ? 1.0 : 0.55) / multiple**0.8] }), gains)
    low = shape(voice(hertz.map { |value| value * 0.5 * 1.004 }, (1..14).map { |multiple| [multiple, 0.6 / multiple**0.8] }), gains)
    add(out, turn * 1.2, mix(horn, low), 1.0, around: true)
  end
  horn = speaker(out, low: 260, high: 3000, drive: 1.3)
  mix(horn, loud(room(horn, 2.4, size: 1.5, bright: 2200, around: true), 0.7))
end

sound("motor", 3, 0.6, loop: true) do
  hum = voice(Array.new(3 * RATE, 50.0), [[1, 0.8], [2, 1.0], [3, 0.35], [4, 0.45], [6, 0.25], [8, 0.16], [12, 0.08]])
  hum = hum.map { |sample| Math.tanh(sample * 0.9) }
  gear = shape(voice(Array.new(3 * RATE, 318.0), [[1, 0.35], [2, 0.18], [3, 0.08]]), swell(3, 27, 0.1, 0.4, 1.0))
  teeth = silence(3)
  54.times { |index| add(teeth, index / 18.0, burst(0.05, 0.006, 2100, 300), RANDOM.rand(0.7..1.2), around: true) }
  rumble = circular(noise(3 * RATE)) { |twice| resonate(low_pass(twice, 300), 72, 2.0) }
  mix(loud(hum, 0.5), loud(gear, 0.5), loud(teeth, 0.6), loud(shape(rumble, swell(3, 9, 0.0, 0.6, 1.0)), 2.2))
end

def steel(seconds, base, fall)
  ratios = [[1.0, 1.0, 1.0], [1.47, 0.7, 0.8], [2.09, 0.6, 0.7], [2.56, 0.45, 0.55], [3.39, 0.35, 0.45], [4.08, 0.25, 0.35], [5.66, 0.2, 0.25], [7.1, 0.12, 0.18]]
  ring(seconds, ratios.map { |ratio, gain, part| [base * ratio, gain, fall * part] })
end

sound("clank", 1.6, 0.8) do
  out = silence(1.6)
  add(out, 0, steel(1.4, 168, 0.30), 0.7)
  add(out, 0, ring(0.5, [[58, 1.6, 0.12], [91, 0.9, 0.09]]))
  add(out, 0, burst(0.2, 0.020, 3200, 200), 1.4)
  add(out, 0.055, steel(1.2, 226, 0.18), 0.35)
  add(out, 0.055, burst(0.1, 0.010, 4200, 600), 0.7)
  mix(out, loud(room(out, 1.4, size: 1.2, bright: 2400), 0.5))
end

sound("grind", 2.6, 0.75) do
  count = (2.6 * RATE).round
  wander = curve(2.6, [[0, 520], [0.35, 760], [0.8, 610], [1.3, 880], [1.75, 690], [2.1, 540], [2.6, 330]])
  wander = wander.each_with_index.map { |hertz, index| hertz * (1 + 0.035 * Math.sin(TAU * 23 * index / RATE) + 0.02 * Math.sin(TAU * 37.7 * index / RATE)) }
  scream = voice(wander, [[1, 0.6], [1.49, 0.5], [2.03, 0.45], [2.97, 0.35], [4.1, 0.2], [5.3, 0.12]])
  scream = scream.map { |sample| Math.tanh(sample * 1.6) }
  scrape = resonate(noise(count), wander.map { |hertz| hertz * 2.6 }, 2.5)
  stick = Array.new(count) { |index| 0.45 + 0.55 * (Math.sin(TAU * 11.3 * index / RATE) * 0.5 + 0.5)**2 }
  low = resonate(noise(count), 95, 2.5)
  chatter = silence(2.6)
  at = 0.0
  while at < 2.2
    add(chatter, at, steel(0.25, RANDOM.rand(210..420), 0.04), RANDOM.rand(0.3..1.0))
    at += RANDOM.rand(0.05..0.13)
  end
  body = mix(loud(shape(scream, stick), 0.33), loud(shape(scrape, stick), 1.5), loud(low, 1.3), loud(chatter, 0.35))
  body = shape(body, curve(2.6, [[0, 0], [0.05, 1], [1.7, 0.9], [2.1, 0.35], [2.6, 0]]))
  mix(body, loud(room(body, 1.5, size: 1.3, bright: 2600), 0.35))
end

sound("slam", 4, 0.95) do
  out = silence(4)
  add(out, 0, ring(1.4, [[38, 2.4, 0.34], [57, 1.7, 0.24], [83, 1.0, 0.16]]))
  add(out, 0, steel(2.6, 104, 0.55), 0.9)
  add(out, 0, steel(2.2, 287, 0.42), 1.3)
  add(out, 0.012, steel(1.6, 463, 0.26), 0.8)
  add(out, 0, burst(0.5, 0.05, 2600, 60), 2.4)
  add(out, 0, burst(0.7, 0.09, 1900, 420), 3.0)
  add(out, 0.13, ring(0.6, [[44, 0.9, 0.16], [71, 0.6, 0.12]]))
  add(out, 0.13, steel(1.2, 331, 0.2), 0.7)
  add(out, 0.13, burst(0.3, 0.03, 2400, 500), 1.4)
  out = out.map { |sample| Math.tanh(sample * 0.9) }
  26.times do
    at = 0.25 + 1.9 * RANDOM.rand**1.6
    hertz = RANDOM.rand(700..2600)
    add(out, at, burst(0.06, RANDOM.rand(0.003..0.012), hertz, hertz * 0.3), RANDOM.rand(0.1..0.55) * (1.3 - at / 2.4))
  end
  dust = high_pass(low_pass(noise(4 * RATE), 1500), 180)
  add(out, 0, shape(dust, curve(4, [[0, 0], [0.12, 0.5], [0.6, 0.35], [2.6, 0.05], [4, 0]])), 0.5)
  mix(out, loud(room(out, 2.6, size: 1.6, bright: 1800), 0.7))
end

sound("knock", 3, 0.7) do
  out = silence(3)
  strike = lambda do |start, gain, tones, bright|
    body = Array.new((0.22 * RATE).round) do |index|
      t = index.fdiv(RATE)
      tones.sum { |hertz, part| Math.sin(TAU * hertz * t) * part * Math.exp(-t * (18 + hertz / 14.0)) }
    end
    tap = shape(low_pass(noise(body.size), bright), body.each_index.map { |index| Math.exp(-index.fdiv(RATE) * 130) })
    add(out, start, mix(body, loud(tap, 0.5)), gain)
  end
  [0.05, 0.27, 0.49].each { |start| strike.call(start, 1.0, [[172, 1.0], [309, 0.6], [521, 0.3]], 3400) }
  [1.45, 1.80, 2.15].each { |start| strike.call(start, 0.62, [[88, 1.0], [141, 0.5]], 420) }
  far = room(out, 1.2, size: 1.1, bright: 1400)
  shape(mix(out, loud(far, 0.25)), curve(3, [[0, 1], [2.7, 1], [3, 0]]))
end

sound("door_sea", 6, 0.6) do
  creak = curve(1.2, [[0, 95], [0.4, 150], [0.8, 118], [1.2, 185]]).map { |hertz| hertz * RANDOM.rand(0.985..1.015) }
  creak = resonate(voice(creak, (1..14).map { |multiple| [multiple, 1.0 / multiple**0.6] }), 1150, 3)
  creak = shape(creak, curve(1.2, [[0, 0], [0.15, 1], [0.6, 0.4], [0.95, 1], [1.2, 0]]))
  surf = low_pass(noise((6 * RATE).round), 1500)
  surf = shape(surf, curve(6, [[0, 0], [0.8, 0.1], [2.2, 0.9], [3.4, 0.25], [4.6, 0.8], [6, 0]]))
  out = loud(surf, 0.8)
  add(out, 0.05, creak, 0.5)
  bell = Array.new((2.6 * RATE).round) do |index|
    t = index.fdiv(RATE)
    [[392, 1.0], [784.5, 0.35], [1076, 0.28]].sum { |hertz, part| Math.sin(TAU * hertz * t) * part } * Math.exp(-t * 1.7)
  end
  add(out, 2.4, low_pass(bell, 1800), 0.16)
  mix(loud(out, 0.85), loud(room(out, 2.0, size: 1.4, bright: 2200), 0.3))
end

def finish(name, samples)
  make = SOUNDS.fetch(name)
  abort "#{name} has #{samples.size.fdiv(RATE)} s, not #{make[:seconds]} s" unless samples.size == (make[:seconds] * RATE).round
  return samples unless make[:loop]

  middle = samples.sum / samples.size
  samples.map { |sample| sample - middle }
end

def render(name)
  make = SOUNDS.fetch(name)
  if make[:stereo]
    left, right = make[:make].call.map { |side| finish(name, side) }
    save_stereo(name, left, right, make[:level])
  else
    save(name, finish(name, make[:make].call), make[:level], fade: !make[:loop])
  end
end

names = ARGV.empty? ? SOUNDS.keys.sort_by { |name| -SOUNDS[name][:seconds] } : ARGV
running = 0
failed = false
names.each do |name|
  if running == Etc.nprocessors
    failed |= !Process.wait2[1].success?
    running -= 1
  end
  fork do
    Object.send(:remove_const, :RANDOM)
    RANDOM = Random.new(Zlib.crc32(name))
    render(name)
  end
  running += 1
end
Process.waitall.each { |_, status| failed |= !status.success? }
abort "A sound failed" if failed

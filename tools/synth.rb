# frozen_string_literal: true

require "open3"

RATE = 48_000
TAU = 2 * Math::PI
FOLDER = File.expand_path("../assets/sounds", __dir__)
RANDOM = Random.new(5)

def silence(seconds) = Array.new((seconds * RATE).round, 0.0)

def noise(count) = Array.new(count) { RANDOM.rand(-1.0..1.0) }

def low_pass(samples, hertz)
  amount = 1 - Math.exp(-TAU * hertz / RATE)
  value = 0.0
  samples.map { |sample| value += (sample - value) * amount }
end

def high_pass(samples, hertz)
  low = low_pass(samples, hertz)
  samples.each_with_index.map { |sample, index| sample - low[index] }
end

def add(target, start, samples, gain = 1.0, around: false)
  first = (start * RATE).round
  samples.each_with_index do |sample, index|
    place = first + index
    place %= target.size if around
    target[place] += sample * gain if place < target.size
  end
end

def burst(seconds, fall, low, high)
  body = noise((seconds * RATE).round)
  body = high_pass(low_pass(low_pass(body, low), low), high)
  body.each_with_index.map { |sample, index| sample * Math.exp(-index / (fall * RATE)) * [index / 60.0, 1].min }
end

def ring(seconds, partials)
  Array.new((seconds * RATE).round) do |index|
    t = index.fdiv(RATE)
    partials.sum { |hertz, gain, fall| Math.sin(TAU * hertz * t) * gain * Math.exp(-t / fall) } * [index / 40.0, 1].min
  end
end

def around(samples, seconds)
  over = (seconds * RATE).round
  body = samples[0...-over]
  over.times do |index|
    part = index.fdiv(over)
    body[index] = body[index] * Math.sqrt(part) + samples[body.size + index] * Math.sqrt(1 - part)
  end
  body
end

def save(name, samples, level, fade: true)
  peak = samples.map(&:abs).max
  if fade
    count = [samples.size, 1200].min
    count.times { |index| samples[-1 - index] *= index.fdiv(count) }
  end
  data = samples.map { |sample| (sample / peak * level * 32_767).round }.pack("s<*")
  header = ["RIFF", 36 + data.bytesize, "WAVE", "fmt ", 16, 1, 1, RATE, RATE * 2, 2, 16, "data", data.bytesize]
  File.binwrite("#{FOLDER}/#{name}.wav", header.pack("a4Va4a4VvvVVvva4V") + data)
  puts format("%-11s %.2f s", name, samples.size.fdiv(RATE))
end

def save_stereo(name, left, right, level, step: 1)
  peak = (left + right).map(&:abs).max
  data = left.zip(right).flatten.map { |sample| (sample / peak * level * 32_767 / step).round * step }.pack("s<*")
  command = %W[flac --silent --force --best --endian=little --sign=signed --channels=2 --bps=16 --sample-rate=#{RATE} -o #{FOLDER}/#{name}.flac -]
  _output, status = Open3.capture2(*command, stdin_data: data, binmode: true)
  abort "flac failed" unless status.success?
  puts format("%-11s %.2f s", name, left.size.fdiv(RATE))
end

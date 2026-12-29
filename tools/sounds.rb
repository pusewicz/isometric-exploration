# frozen_string_literal: true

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

def step(pitch)
  out = silence(0.22)
  add(out, 0, burst(0.10, 0.018, 420 * pitch, 60), 2.6)
  add(out, 0.015, burst(0.18, 0.040, 3200 * pitch, 900), 0.5)
  6.times { add(out, RANDOM.rand(0.02..0.13), burst(0.02, 0.004, 6000, 2000), RANDOM.rand(0.1..0.4)) }
  out
end

save("click", burst(0.05, 0.006, 3000, 500).zip(ring(0.05, [[1450, 0.3, 0.008]])).map(&:sum), 0.5)
save("step_left", step(1.0), 0.8)
save("step_right", step(0.86), 0.8)

flare = silence(1.6)
body = burst(1.6, 0.5, 900, 70)
add(flare, 0, body.each_with_index.map { |sample, index| sample * [index / 7000.0, 1].min }, 2.0)
50.times { add(flare, RANDOM.rand(0.05..1.3)**1.3, burst(0.03, 0.003, 9000, 1500), RANDOM.rand(0.2..1.0)) }
save("flare", flare, 0.9)

pump = silence(1.3)
[0.0, 0.42].each do |at|
  creak = Array.new(9000) { |index| t = index.fdiv(RATE); Math.sin(TAU * (520 + 90 * Math.sin(TAU * 9 * t)) * t) * Math.sin(Math::PI * index / 9000) * (Math.sin(TAU * 61 * t)**2) }
  add(pump, at, creak, 0.25)
  add(pump, at + 0.16, ring(0.2, [[180, 1, 0.03], [610, 0.4, 0.02]]), 0.7)
end
30.times { at = RANDOM.rand(0.5..1.15); add(pump, at, ring(0.05, [[RANDOM.rand(500..1500), 1, 0.012]]), 0.18) }
add(pump, 0.5, burst(0.75, 0.3, 2500, 500), 0.9)
save("pump", pump, 0.8)

hammer = silence(0.9)
add(hammer, 0, ring(0.9, [[1130, 1, 0.10], [2870, 0.7, 0.07], [4210, 0.4, 0.04], [5330, 0.3, 0.03]]))
add(hammer, 0, burst(0.05, 0.006, 5000, 300), 2.0)
add(hammer, 0.17, ring(0.6, [[1130, 1, 0.07], [2870, 0.7, 0.05]]), 0.3)
save("hammer", hammer, 0.7)

switch = silence(0.2)
add(switch, 0, burst(0.03, 0.003, 7000, 900))
add(switch, 0.07, burst(0.05, 0.005, 4000, 300), 1.4)
save("switch", switch, 0.6)

bell = ring(5.0, [[73, 1.0, 1.9], [146.6, 0.5, 1.6], [197, 0.6, 1.3], [271, 0.35, 0.9], [402, 0.25, 0.5], [655, 0.2, 0.25]])
add(bell, 0, burst(0.08, 0.01, 1500, 100), 1.5)
save("bell", bell, 0.9)

length = 12
raw = noise((length + 2) * RATE)
deep = low_pass(low_pass(raw, 260), 420)
thin = high_pass(low_pass(low_pass(raw, 900), 900), 420)
wind = deep.each_with_index.map do |sample, index|
  t = index.fdiv(RATE)
  gust = 0.55 + 0.25 * Math.sin(TAU * t / 6) + 0.20 * Math.sin(TAU * t / 4 + 1)
  sample * gust * 1.6 + thin[index] * gust**3 * 1.3
end
wind = around(wind, 2)
[[2.2, 310], [7.9, 262], [9.6, 295]].each { |at, hertz| add(wind, at, ring(3.0, [[hertz, 1, 0.8], [hertz * 2.7, 0.4, 0.3]]), 0.012, around: true) }
save("wind", wind, 0.7, fade: false)

fire = around(low_pass(low_pass(noise(5 * RATE), 500), 700), 1).map { |sample| sample * 1.2 }
130.times { add(fire, RANDOM.rand(0.0..4.0), burst(0.02, RANDOM.rand(0.001..0.004), 9000, 900), RANDOM.rand(0.05..0.8)**2, around: true) }
save("fire", fire, 0.7, fade: false)

shot = silence(1.9)
add(shot, 0, burst(0.05, 0.004, 14_000, 1200), 3.0)
add(shot, 0, burst(0.5, 0.060, 1500, 60), 7.0)
add(shot, 0, ring(0.4, [[62, 1, 0.09], [94, 0.6, 0.06]]), 1.1)
[[0.11, 1.5], [0.19, 0.9], [0.31, 0.7], [0.46, 0.4]].each { |at, gain| add(shot, at, burst(1.3, 0.22, 900, 90), gain) }
save("shot", shot.map { |sample| Math.tanh(sample * 1.4) }, 0.95)

reload = silence(1.6)
add(reload, 0.20, ring(0.12, [[1900, 0.5, 0.012], [760, 1, 0.02]]), 0.7)
add(reload, 0.24, burst(0.06, 0.010, 5000, 500), 0.9)
[0.70, 1.02].each do |at|
  add(reload, at, burst(0.07, 0.016, 2600, 300), 0.8)
  add(reload, at + 0.05, ring(0.08, [[1250, 0.6, 0.012], [2300, 0.3, 0.008]]), 0.5)
end
add(reload, 1.30, ring(0.2, [[540, 1, 0.03], [1480, 0.7, 0.02], [2750, 0.4, 0.012]]), 1.0)
add(reload, 1.30, burst(0.05, 0.006, 6000, 400), 1.6)
save("reload", reload, 0.7)

hit = silence(0.35)
add(hit, 0, burst(0.20, 0.030, 700, 80), 3.0)
add(hit, 0, ring(0.15, [[110, 1, 0.03]]), 0.8)
9.times { add(hit, RANDOM.rand(0.0..0.09), burst(0.03, 0.005, 5000, 1200), RANDOM.rand(0.2..0.6)) }
save("hit", hit, 0.8)

fall = silence(0.9)
add(fall, 0, burst(0.30, 0.050, 320, 40), 4.0)
add(fall, 0.09, burst(0.25, 0.045, 420, 60), 2.0)
add(fall, 0.05, burst(0.70, 0.160, 3000, 700), 0.35)
add(fall, 0.16, ring(0.25, [[820, 0.6, 0.03], [1730, 0.4, 0.02]]), 0.25)
save("fall", fall, 0.8)

def drops(target, count, seconds, low: 1500, high: 9000)
  count.times do
    hertz = RANDOM.rand(low..high)
    gain = 0.1 + RANDOM.rand**3
    add(target, RANDOM.rand(0.0..seconds), burst(0.012, RANDOM.rand(0.0008..0.003), hertz, hertz * 0.4), gain, around: true)
  end
end

RAIN_LOOP = 6
rain = around(high_pass(low_pass(noise((RAIN_LOOP + 1) * RATE), 5000), 900), 1).map { |sample| sample * 0.12 }
drops(rain, 2600, RAIN_LOOP)
save("rain", rain, 0.6, fade: false)

hiss = noise((RAIN_LOOP + 1) * RATE)
downpour = high_pass(low_pass(hiss, 6500), 500)
under = low_pass(low_pass(hiss, 480), 480)
downpour = around(downpour.each_with_index.map { |sample, index| sample * 0.5 + under[index] * 1.1 }, 1)
drops(downpour, 3000, RAIN_LOOP, low: 900, high: 5000)
save("downpour", downpour, 0.7, fade: false)

metal = around(high_pass(low_pass(noise((RAIN_LOOP + 1) * RATE), 2200), 700), 1).map { |sample| sample * 0.06 }
520.times do
  hertz = [430, 612, 890, 1240, 1710].sample(random: RANDOM) * RANDOM.rand(0.96..1.04)
  drop = ring(0.12, [[hertz, 1, 0.018], [hertz * 2.32, 0.5, 0.010], [hertz * 4.1, 0.25, 0.005]])
  add(metal, RANDOM.rand(0.0..RAIN_LOOP.to_f), drop, 0.06 + 0.6 * RANDOM.rand**3, around: true)
end
save("rain_metal", metal, 0.6, fade: false)

def rumble(seconds, hertz, rolls, rise)
  body = low_pass(low_pass(low_pass(noise((seconds * RATE).round), hertz), hertz), hertz * 2)
  body = high_pass(body, 28)
  swells = Array.new(rolls) { |index| [seconds * 0.75 * index / rolls + RANDOM.rand(0.0..0.35), RANDOM.rand(0.35..1.0), RANDOM.rand(0.25..0.8)] }
  body.each_with_index.map do |sample, index|
    t = index.fdiv(RATE)
    level = swells.sum { |at, gain, fall| t < at ? 0 : gain * (1 - Math.exp(-(t - at) / rise)) * Math.exp(-(t - at) / fall) }
    sample * level * Math.exp(-t / (seconds * 0.45))
  end
end

thunder = silence(6.0)
[[0.0, 1.0], [0.045, 0.7], [0.11, 1.0], [0.16, 0.5], [0.27, 0.8], [0.41, 0.4]].each do |at, gain|
  add(thunder, at, burst(0.25, 0.028, 7000, 250), gain * 1.6)
  add(thunder, at, burst(0.7, 0.12, 900, 50), gain * 3.0)
end
add(thunder, 0.05, rumble(5.9, 170, 9, 0.03), 22)
save("thunder", thunder.map { |sample| Math.tanh(sample * 1.2) }, 0.95)

far = rumble(7.0, 95, 8, 0.25)
save("thunder_far", far.map { |sample| Math.tanh(sample * 60) }, 0.9)

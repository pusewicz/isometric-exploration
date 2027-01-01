# frozen_string_literal: true

LOOK_SOURCE = "src/shared/look.odin"
RULES_SOURCE = "src/game/state.odin"
SETTINGS_SOURCE = "src/shared/settings.odin"
LOOK_DIR = "#{BUILD_DIR}/look".freeze
SHEET_CLIPS = { "walk" => 8, "use" => 14, "fidget" => 12, "stalk" => 8, "shoot" => 12, "reload" => 16, "hurt" => 6, "fall" => 12 }.freeze
SHEET_COLUMN = 72
SHEET_HEIGHT = 480
PORTRAIT_CROP = "60x86+150+157"
PINNED_SEEDS = File.read(RULES_SOURCE)[/^PINNED_SEEDS :: ([\d_]+)/, 1].delete("_").to_i
CAMERA_PLACES = File.read(RULES_SOURCE)[/^CAMERA_PLACES :: (\d+)/, 1].to_i
TURN_POSES = File.read(RULES_SOURCE)[/^TURN_POSES :: (\d+)/, 1].to_i
PINNED_FLASH = File.read("src/game/weather.odin")[/^PINNED_STRIKE_SECONDS :: (\d+)/, 1].to_i + 0.05
FRAME_TIME_LIMIT_MS = 6.0
DAY_HOURS = File.read("src/game/clock.odin")[/^DAY_HOURS :: (\d+)/, 1].to_i
YEAR_DAYS = File.read("src/game/calendar.odin")[/^YEAR_DAYS :: (\d+)/, 1].to_i

def look_values(type, source = LOOK_SOURCE)
  body = File.read(source)[/^#{type} :: enum \w+ \{(.*?)^\}/m, 1]
  body.scan(/^\s+(\w+)/).flatten.map(&:downcase)
end

def look_digit(values, name)
  index = values.index(name.to_s.downcase) || abort("#{name} is not one of #{values.join(", ")}")
  [index, values.size]
end

def pinned_seed(mood: "day", palette: "full", rate: "rate_10", resolution: "fine", off: [], exhibit: "none", place: 0, turn: 0, weather: "clear", character: "drifter", hour: nil, day: 0, outfit: "none")
  features = look_values("Feature")
  hidden = off.sum { |name| 1 << look_digit(features, name).first }
  digits = [look_digit(look_values("Mood"), mood), look_digit(look_values("Palette_Choice"), palette),
            look_digit(look_values("Rate_Choice"), rate), look_digit(look_values("Resolution"), resolution),
            [hidden, 1 << features.size], look_digit(look_values("Exhibit", RULES_SOURCE), exhibit), [Integer(place), CAMERA_PLACES],
            [Integer(turn), TURN_POSES], look_digit(look_values("Weather"), weather),
            look_digit(look_values("Character", SETTINGS_SOURCE), character), [hour ? Integer(hour) + 1 : 0, DAY_HOURS + 1],
            [Integer(day), YEAR_DAYS + 1], look_digit(look_values("Outfit", RULES_SOURCE), outfit)]
  PINNED_SEEDS + digits.reverse.reduce(0) { |code, (value, count)| code * count + value }
end

def look_choice
  choice = %w[mood palette rate resolution exhibit place turn weather character hour day outfit].select { |name| ENV[name.upcase] }.to_h { |name| [name.to_sym, ENV[name.upcase]] }
  choice[:off] = ENV["OFF"].downcase.split(",") if ENV["OFF"]
  choice
end

def potato_option
  ENV["POTATO"] == "1" ? ["-potato"] : []
end

def look_shot(output, at: 1, width: 1280, height: 720, bot: true, **choice)
  directory = output.delete_suffix(".png")
  text, status = Open3.capture2e(FAST_BINARY, "-record:#{directory}", "-seed:#{pinned_seed(**choice)}", "-from:#{at}",
                                 "-width:#{width}", "-height:#{height}", *("-bot" if bot), *potato_option, *ray_flags)
  abort text unless status.success?
  mv "#{directory}/picture.png", output, verbose: false
  rm_rf directory, verbose: false
  output
end

def ray_flags
  ENV["RAYS"] == "1" ? ["-rays:on"] : []
end

def look_size
  %w[WIDTH HEIGHT AT].filter_map { |name| [name.downcase.to_sym, ENV[name]] if ENV[name] }.to_h
end

desc "Save one picture (MOOD, PALETTE, RATE, RESOLUTION, OFF, PLACE 0-11, TURN 0-18, WEATHER, CHARACTER, HOUR 0-23, DAY 0-365, OUTFIT, AT, WIDTH, HEIGHT, OUT, POTATO=1)"
task look: "build:fast" do
  mkdir_p LOOK_DIR, verbose: false
  puts look_shot(ENV.fetch("OUT", "#{LOOK_DIR}/look.png"), **look_size, **look_choice)
end

namespace :look do
  desc "Save pictures of all places in one mood and join them"
  task places: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    pictures = (1...CAMERA_PLACES).map { |place| look_shot("#{LOOK_DIR}/place_#{place}.png", **look_size, **look_choice, place:) }
    sh "magick", "montage", *pictures, "-tile", "3x", "-geometry", "640x360+4+4", "-background", "#101014", "#{LOOK_DIR}/places.png", verbose: false
    puts "#{LOOK_DIR}/places.png"
  end

  desc "Save pictures of all weathers in all times of day and join them (PLACE)"
  task weathers: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    pairs = look_values("Weather").product(look_values("Mood"))
    pictures = pairs.map { |weather, mood| look_shot("#{LOOK_DIR}/#{weather}_#{mood}.png", **look_size, **look_choice, weather:, mood:) }
    sh "magick", "montage", *pictures, "-tile", "#{look_values("Mood").size}x", "-geometry", "640x360+4+4", "-background", "#101014", "#{LOOK_DIR}/weathers.png", verbose: false
    puts "#{LOOK_DIR}/weathers.png"
  end

  desc "Save pictures of the camp from #{TURN_POSES - 3} free camera directions and join them"
  task turns: "build:fast" do
    pictures = (2...TURN_POSES - 1).map { |turn| look_shot("#{LOOK_DIR}/turn_#{turn}.png", **look_size, **look_choice, turn:) }
    sh "magick", "montage", *pictures, "-tile", "4x", "-geometry", "640x360+4+4", "-background", "#101014", "#{LOOK_DIR}/turns.png", verbose: false
    puts "#{LOOK_DIR}/turns.png"
  end

  desc "Save the contact sheets: frames in columns, the six directions in rows (PERSON, CLIP, CHARACTER, OUTFIT)"
  task sheet: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    exhibits = (look_values("Exhibit", RULES_SOURCE) - ["none"]).map { |name| name.split("_") }
    exhibits.select! { |person, clip| [person, nil].include?(ENV["PERSON"]) && [clip, nil].include?(ENV["CLIP"]) }
    abort "No sheet has this PERSON and CLIP" if exhibits.empty?
    exhibits.each do |person, clip|
      width = SHEET_CLIPS.fetch(clip) * SHEET_COLUMN
      sheet = look_shot("#{LOOK_DIR}/#{person}_#{clip}.png", at: 0.1, width:, height: SHEET_HEIGHT, resolution: "normal", **look_choice, exhibit: "#{person}_#{clip}")
      sh "magick", sheet, "-filter", "point", "-resize", "200%", sheet, verbose: false
      puts sheet
    end
  end

  desc "Save a video of the bot (the variables of look, and SECONDS)"
  task video: "build:fast" do
    directory = ENV.fetch("OUT", "#{LOOK_DIR}/video")
    size = %w[WIDTH HEIGHT].filter_map { |name| "-#{name.downcase}:#{ENV[name]}" if ENV[name] }
    sh FAST_BINARY, "-record:#{directory}", "-bot", "-seed:#{pinned_seed(**look_choice)}", "-from:#{ENV.fetch("AT", "0")}",
       "-seconds:#{ENV.fetch("SECONDS", "20")}", *size, *ray_flags, verbose: false
    join_video directory
  end

  desc "Make the color table again from unlimited pictures of all moods"
  task palette: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    shots = look_values("Mood").product((1...CAMERA_PLACES).to_a)
    pictures = shots.map { |mood, place| look_shot("#{LOOK_DIR}/raw_#{mood}_#{place}.png", mood:, place:, palette: "off", off: ["dither"]) }
    pictures += look_values("Mood").map { |mood| look_shot("#{LOOK_DIR}/raw_#{mood}_flight.png", at: 24, mood:, turn: TURN_POSES - 1, palette: "off", off: ["dither"]) }
    skies = (look_values("Weather") - ["clear"]).map { |weather| [weather, 1] } << ["storm", PINNED_FLASH]
    pictures += look_values("Mood").product(skies, [1, 4]).map do |mood, (weather, at), place|
      look_shot("#{LOOK_DIR}/raw_#{mood}_#{weather}_#{at}_#{place}.png", at:, mood:, weather:, place:, palette: "off", off: ["dither"])
    end
    pictures += %w[drifter_walk tinker_walk keeper_walk raider_stalk].map { |exhibit| look_shot("#{LOOK_DIR}/raw_#{exhibit}.png", at: 0.1, palette: "off", off: ["dither"], exhibit:) }
    ruby "--yjit", "tools/palette.rb", *pictures
    sh "odinfmt", "-w", "src/view/palette_colors.odin", verbose: false
  end
end

desc "Draw all moods, places and exhibits without a window, with GPU validation"
task gpu: "build:debug" do
  choices = look_values("Mood").each_with_index.map { |mood, index| { mood:, place: index + 1 } }
  choices += look_values("Weather").map { |weather| { weather:, mood: "morning", place: 4 } }
  choices += look_values("Resolution").map { |resolution| { resolution: } }
  choices += [{ off: look_values("Feature") }, { palette: "small" }, { exhibit: "keeper_walk" }]
  choices.each do |choice|
    output, status = Open3.capture2e(GPU_VALIDATION, host_binary(:debug), "-record:#{LOOK_DIR}/validation", "-bot", *ray_flags,
                                     "-seed:#{pinned_seed(**choice)}", "-from:0.1")
    unexpected = output.lines.grep_v(/Validation Enabled|INFO/).grep(/validation|assert|error/i)
    abort "#{choice}:\n#{output}" if !status.success? || unexpected.any?
  end
  puts "The GPU validation found no fault in #{choices.size} pictures"
end

def speed_measure(mood, *options)
  text, status = Open3.capture2e(host_binary(:release), "-record:#{LOOK_DIR}/measure", "-bot", "-seed:#{pinned_seed(**look_choice, mood:)}", "-from:#{ENV.fetch("AT", "1")}",
                                 "-width:#{ENV.fetch("WIDTH", "2560")}", "-height:#{ENV.fetch("HEIGHT", "1440")}", "-measure", *ray_flags, *options)
  abort text unless status.success?
  text
end

def speed_moods
  ENV["MOOD"] ? [ENV["MOOD"].downcase] : look_values("Mood")
end

desc "Measure the picture time on the graphics card (the variables of look)"
task "speed:gpu": "build:release" do
  speed_moods.each do |mood|
    text = speed_measure(mood)
    time = text[/median ([\d.]+) ms/, 1].to_f
    puts format("%-7s %.2f ms", mood, time)
    text.scan(/^  Graphics, (.+): median ([\d.]+) ms/) { |name, spent| puts format("  %-13s %.2f ms", name, spent.to_f) }
    warn "WARNING: #{mood} is above #{FRAME_TIME_LIMIT_MS} ms" if time > FRAME_TIME_LIMIT_MS
  end
end

desc "Measure frames in a row, as in the game (the variables of look, SECONDS, MOVING: units of the view in a second, POTATO=1: with Potato mode)"
task "speed:frames": "build:release" do
  speed_moods.each do |mood|
    text = speed_measure(mood, "-seconds:#{ENV.fetch("SECONDS", "2")}", "-moving:#{ENV.fetch("MOVING", "0")}", *potato_option)
    mean, middle, slowest = text.match(/mean ([\d.]+) ms, median ([\d.]+) ms, slowest ([\d.]+) ms/).captures.map(&:to_f)
    puts format("%-7s mean %.2f ms, median %.2f ms, slowest %.2f ms", mood, mean, middle, slowest)
    warn "WARNING: #{mood} has a frame above #{FRAME_TIME_LIMIT_MS} ms" if slowest > FRAME_TIME_LIMIT_MS
  end
end

namespace :assets do
  desc "Draw the pictures of the characters for the page of the browser version"
  task portraits: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    look_values("Character", SETTINGS_SOURCE).each do |character|
      sheet = look_shot("#{LOOK_DIR}/portrait.png", at: 0.1, width: SHEET_CLIPS.fetch("walk") * SHEET_COLUMN, height: SHEET_HEIGHT, resolution: "normal",
                                                    exhibit: "drifter_walk", character:)
      sh "magick", sheet, "-crop", PORTRAIT_CROP, "+repage", "-filter", "point", "-resize", "200%", "-strip", "web/#{character}.png", verbose: false
    end
  end
end

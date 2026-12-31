# frozen_string_literal: true

BLOOD_REFERENCE_DIR = "#{BUILD_DIR}/blood_references".freeze

def blood_scene(game, name, arguments)
  directory = "#{BLOOD_REFERENCE_DIR}/#{name}"
  mkdir_p directory, verbose: false
  options = [*arguments, *REFERENCE_SIZE].flat_map { |argument| "-#{argument}".split(":") }
  state = reference_hash(game, "--record", directory, "--bot", *options)
  { "#{name} state" => state, "#{name} sound" => Digest::SHA256.file("#{directory}/sound.wav").hexdigest }
end

def blood_reference_results
  game = blood_game
  playtest = blood_program("playtest")
  rm_rf BLOOD_REFERENCE_DIR, verbose: false
  bot = -> { { "bot state" => reference_hash(playtest, REFERENCE_SEEDS) } }
  scenes = reference_scenes.map { |name, arguments| -> { blood_scene(game, name, arguments) } }
  in_parallel([bot, *scenes], &:call).reduce(:merge)
end

def blood_different_results
  expected = File.readlines(REFERENCE_RESULTS, chomp: true).to_h { |line| line.split(": ") }
  results = blood_reference_results
  names = (expected.keys | results.keys).reject { |name| expected[name] == results[name] }
  names.map { |name| "#{name}: #{results[name] || "missing"}, not #{expected[name] || "in the references"}" }
end

def blood_different_pictures
  reference = blood_program("reference")
  in_parallel(reference_scenes.keys) do |name|
    directory = "#{BLOOD_REFERENCE_DIR}/#{name}"
    output, status = Open3.capture2e(reference, "#{REFERENCE_DIR}/#{name}.png", "#{directory}/picture.png", "#{directory}/difference.png")
    "#{name} picture: #{output.strip}. See #{directory}" unless status.success?
  end.compact
end

namespace :blood do
  desc "Let the bot play SEEDS seeds (default 500) with the Blood rules, and print the length, the losses and the hits of the fights"
  task :fights do
    sh blood_program("fights"), ENV.fetch("SEEDS", "500")
  end

  desc "Measure the Blood rules with the bot and the building of the frame, and warn above the limits in game.rb"
  task speed: %i[libraries assets blood_game_info] do
    output, status = Open3.capture2(blood_program("speed"))
    abort "The measurement failed" unless status.success?
    output.scan(/^(\w+) ([\d.]+) ([\d.]+)$/).each do |name, middle, slow|
      limit = SPEED_LIMITS.fetch(name)
      puts "#{name}: #{middle} us, slowest 1 % above #{slow} us, limit #{limit} us"
      warn "WARNING: #{name} is slower than its limit" if middle.to_f > limit
    end
  end

  desc "Measure the Blood rules, the messages and the frame with a full camp, without a network"
  task "server:speed": %i[assets blood_game_info] do
    sh blood_program("crowd")
  end

  desc "Compare pictures, sound and states of the Blood game with references"
  task "reference:check": %i[libraries assets blood_game_info] do
    check_references blood_different_results + blood_different_pictures
    puts "All results and #{reference_scenes.size} pictures are equal to the references"
  end

  desc "Compare only sound and states of the Blood game with references, for a computer that draws other pictures"
  task "reference:results": %i[libraries assets blood_game_info] do
    check_references blood_different_results
    puts "All results are equal to the references"
  end

  desc "Fail if the newest save version of the Blood game has no sample"
  task "save:check" do
    sh blood_program("save_sample"), "src/game/saves", "--check"
  end

  desc "Keep a sample of the newest save version of the Blood game in src/game/saves, before a release"
  task "save:sample" do
    sh blood_program("save_sample"), "src/game/saves"
  end
end

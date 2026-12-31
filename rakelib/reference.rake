# frozen_string_literal: true

REFERENCE_DIR = "references"
REFERENCE_RESULTS = "#{REFERENCE_DIR}/results.txt".freeze
REFERENCE_WORK_DIR = "#{BUILD_DIR}/references".freeze
REFERENCE_BINARY = "#{HOST_BUILD_DIR}/reference/#{GAME.fetch(:id)}#{EXECUTABLE}".freeze
REFERENCE_SEEDS = "100"
REFERENCE_SIZE = %w[-width:640 -height:360].freeze

def reference_hash(*command)
  output, status = Open3.capture2e(*command)
  abort output unless status.success?
  output[/hash (\h+)/i, 1] || abort("The output has no state hash:\n#{output}")
end

def reference_scenes
  looks = REFERENCE_LOOKS.transform_values do |look|
    ["-seed:#{pinned_seed(**look.except(:at))}", "-from:#{look.fetch(:at)}"]
  end
  REFERENCE_SCENES.merge(looks)
end

def reference_build(shipped:)
  load_visual_studio
  in_parallel(%i[game playtest reference]) do |part|
    case part
    when :game then shipped ? build_host(:release) : build_host(:release, *FAST_BUILD_FLAGS, output: REFERENCE_BINARY)
    else build_tool(part, *FAST_BUILD_FLAGS)
    end
  end
  shipped ? host_binary(:release) : REFERENCE_BINARY
end

def reference_scene(binary, name, arguments)
  directory = "#{REFERENCE_WORK_DIR}/#{name}"
  state = reference_hash(binary, "-record:#{directory}", "-bot", *arguments, *REFERENCE_SIZE)
  { "#{name} state" => state, "#{name} sound" => Digest::SHA256.file("#{directory}/sound.wav").hexdigest }
end

def reference_results(shipped: ENV["SHIPPED"] == "1")
  binary = reference_build(shipped:)
  rm_rf REFERENCE_WORK_DIR, verbose: false
  bot = -> { { "bot state" => reference_hash("#{HOST_BUILD_DIR}/tools/playtest#{EXECUTABLE}", "-seeds:#{REFERENCE_SEEDS}") } }
  scenes = reference_scenes.map { |name, arguments| -> { reference_scene(binary, name, arguments) } }
  in_parallel([bot, *scenes], &:call).reduce(:merge)
end

def different_picture(name)
  directory = "#{REFERENCE_WORK_DIR}/#{name}"
  output, status = Open3.capture2e("#{HOST_BUILD_DIR}/tools/reference#{EXECUTABLE}", "#{REFERENCE_DIR}/#{name}.png",
                                   "#{directory}/picture.png", "#{directory}/difference.png")
  "#{name} picture: #{output.strip}. See #{directory}" unless status.success?
end

def different_pictures
  in_parallel(reference_scenes.keys) { |name| different_picture(name) }.compact
end

def different_results(...)
  expected = File.readlines(REFERENCE_RESULTS, chomp: true).to_h { |line| line.split(": ") }
  results = reference_results(...)
  names = (expected.keys | results.keys).reject { |name| expected[name] == results[name] }
  names.map { |name| "#{name}: #{results[name] || "missing"}, not #{expected[name] || "in the references"}" }
end

def check_references(differences)
  return if differences.empty?

  abort "Different from the references:\n  #{differences.join("\n  ")}\nIf this is intended, run `rake reference:update`"
end

namespace :reference do
  desc "Compare pictures, sound and states of the bot with #{REFERENCE_DIR} (SHIPPED=1 uses the slower build that players get)"
  task check: :generated do
    check_references different_results + different_pictures
    puts "All results and #{reference_scenes.size} pictures are equal to the references"
  end

  desc "Compare only sound and states with #{REFERENCE_DIR}, for a computer that draws other pictures, as on GitHub"
  task results: :generated do
    check_references different_results(shipped: true)
    puts "All results are equal to the references"
  end

  desc "Replace the references with the results of this version, after you looked at them"
  task update: :generated do
    results = reference_results
    rm_rf REFERENCE_DIR, verbose: false
    mkdir_p REFERENCE_DIR, verbose: false
    reference_scenes.each_key do |name|
      cp "#{REFERENCE_WORK_DIR}/#{name}/picture.png", "#{REFERENCE_DIR}/#{name}.png", verbose: false
    end
    File.write(REFERENCE_RESULTS, results.map { |name, value| "#{name}: #{value}\n" }.join)
    puts "Look at the pictures in #{REFERENCE_DIR} before you commit them"
  end
end

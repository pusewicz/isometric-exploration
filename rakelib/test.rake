# frozen_string_literal: true

REFUSED_PACKAGES = {
  "src/game" => ['deps: [Dep { name: "view" }]', 'deps: [Dep { name: "platform" }]', "caps: [.Clock]", "caps: [\n    .Random\n  ]", "ffi: Ffi {}"],
  "src/view" => ['deps: [Dep { name: "renderer" }]', 'deps: [Dep { name: "passes" }]', 'deps: [Dep { name: "sdl", allow_ffi: true }]', "caps: [.Fs]"],
  "src/shared" => ['deps: [Dep { name: "game" }]', 'deps: [Dep { name: "audio" }]'],
  "src/engine/renderer" => ['deps: [Dep { name: "passes" }]', 'deps: [Dep { name: "view" }]'],
  "src/passes" => ['deps: [Dep { name: "game" }]', 'deps: [Dep { name: "host" }]']
}.freeze

desc "Run all tests"
task test: %w[test:packages test:layers test:private]

namespace :test do
  desc "Run the tests of the Blood packages (NAME: a part of the names)"
  task packages: :generated do
    mkdir_p "#{BUILD_DIR}/fuzz", verbose: false
    blood "test", *BLOOD_PACKAGES, "--slowest", "5", *(["-k", ENV["NAME"]] if ENV["NAME"])
  end

  desc "Prove that the layer check refuses each forbidden package"
  task :layers do
    accepted = REFUSED_PACKAGES.flat_map do |layer, lines|
      lines.select { |line| layer_faults(layer, "Package {\n  name: \"test\"\n  #{line}\n}\n").empty? }.map { |line| "#{layer}: #{line}" }
    end
    abort "The layer check accepts:\n#{accepted.join("\n")}" if accepted.any?
    permitted = LAYERS.map { |layer, names| [layer, names.map { |name| "Dep { name: \"#{name}\" }" }.join(", ")] }
    refused = permitted.reject { |layer, list| layer_faults(layer, "Package {\n  deps: [#{list}]\n}\n").empty? }
    abort "The layer check refuses permitted packages: #{refused.map(&:first).join(", ")}" if refused.any?
    puts "The layer check refuses #{REFUSED_PACKAGES.values.sum(&:size)} forbidden packages"
  end
end

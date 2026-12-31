# frozen_string_literal: true

LAYERS = {
  "src/shared" => [],
  "src/protocol" => %w[shared],
  "src/game" => %w[protocol shared],
  "src/view" => %w[atlas game image materials protocol shared],
  "src/exchange" => %w[game protocol shared view],
  "src/module" => %w[exchange game protocol shared view],
  "src/engine/gpu" => %w[shared],
  "src/engine/renderer" => %w[gpu image shared],
  "src/passes" => %w[assets gpu image renderer shared]
}.freeze
PURE_LAYERS = %w[src/shared src/protocol src/game src/view].freeze

def layer_faults(layer, text)
  depends = text.scan(/Dep \{ name: "([^"]+)"/).flatten - LAYERS.fetch(layer)
  faults = depends.map { |name| "#{layer} must not use #{name}" }
  return faults unless PURE_LAYERS.include?(layer)

  faults << "#{layer} must not ask for the system (caps)" if text.match?(/\bcaps:\s*\[\s*\./)
  faults << "#{layer} must not call C (ffi)" if text.match?(/\bffi:/)
  faults
end

def format_faults(path, text)
  faults = []
  faults << "a tab" if text.include?("\t")
  faults << "a space at the end of a line" if text.match?(/ $/)
  faults << "an indentation that is not a multiple of two spaces" if text.match?(/^(?:  )* \S/)
  faults << "not exactly one empty end of the file" unless text.end_with?("\n") && !text.end_with?("\n\n")
  faults.map { |fault| "#{path} has #{fault}" }
end

desc "Run all static checks"
task lint: %w[lint:format lint:layers lint:types]

namespace :lint do
  task :format do
    faults = BLOOD_SOURCES.flat_map { |path| format_faults(path, File.read(path, encoding: "UTF-8")) }
    abort faults.join("\n") if faults.any?
  end

  desc "Fail if a layer uses a package that it must not know"
  task :layers do
    faults = LAYERS.each_key.flat_map { |layer| layer_faults(layer, File.read("#{layer}/package.blood")) }
    abort faults.join("\n") if faults.any?
    package = File.read("src/desktop/package.blood")
    abort "src/desktop/package.blood has another version or name than game.rb" unless package.include?("version: \"#{GAME.fetch(:version)}\"") && package.include?("product: \"#{GAME.fetch(:name)}\"")
  end

  desc "Check the types, the effects and the ownership of all packages"
  task types: %i[libraries sources] do
    blood "check", *BLOOD_PACKAGES
  end

  desc "Show the advice of Blood about style and dead code; it can fail for code that is correct"
  task advice: :sources do
    blood "lint", *BLOOD_PACKAGES
  end
end

# frozen_string_literal: true

SLANG_VERSION = "2026.24.2"
SLANG_CHECKSUMS = {
  "windows-x86_64" => "b02d0ed88d9268734266d41f42b9b813aa55df7aef0d7356bce8f27eaf14bf60",
  "linux-x86_64" => "3f44ec49175057f46ec4391d632c0ee32088e44c84b621694f744684cf39bafc",
  "macos-aarch64" => "e32ec16326f23a1fe707d8006c185497f74e85075645ecf87c628d7d7b1f362f"
}.freeze
SLANG_DIR = "#{TOOLS_DIR}/slang-#{SLANG_VERSION}-#{HOST_PLATFORM}".freeze
SLANG_COMPILER = "#{SLANG_DIR}/bin/slangc#{EXECUTABLE}".freeze

SHADER_SOURCE_DIR = "src/passes/shaders"
SHADER_DIR = "#{BUILD_DIR}/shaders".freeze
SHADER_INCLUDE = /^\s*#include\s+"([^"]+)"/
SHADER_SOURCES = FileList["#{SHADER_SOURCE_DIR}/*.{vert,frag,comp}.slang"]
RAY_SOURCES = FileList["#{SHADER_SOURCE_DIR}/*.ray.slang"]
RAY_TARGET = %w[-target metal -stage compute -entry compute_main -line-directive-mode none].freeze
RAY_FLAGS_LINE = "raytracing::intersection_params params;\n"
RAY_FIRST_HIT = "if (flags & 0x04) params.accept_any_intersection(true);\n"
SHADER_STAGES = {
  ".vert" => %w[-stage vertex -entry vertex_main],
  ".frag" => %w[-stage fragment -entry fragment_main],
  ".comp" => %w[-stage compute -entry compute_main]
}.freeze
SHADER_TARGET = %w[-target wgsl].freeze
WGSL_PREFIX = "diagnostic(off, derivative_uniformity);\n"
WGSL_USELESS_ATTRIBUTE = /@interpolate\(flat\)(?!\s*@location)/
WGSL_REFUSED_ARGUMENT = /^fn .*ptr<uniform/
SHADER_FLAGS = %w[-fvk-use-entrypoint-name -matrix-layout-column-major -warnings-as-errors all].freeze

def shader_includes(source, found = [])
  File.read(source).scan(SHADER_INCLUDE).flatten.each do |name|
    path = "#{SHADER_SOURCE_DIR}/#{name}"
    next if found.include?(path)

    found << path
    shader_includes(path, found)
  end
  found
end

SHADER_SOURCES.each do |source|
  output = source.pathmap("#{SHADER_DIR}/%n.wgsl")
  file output => [__FILE__, source, *shader_includes(source)] do
    abort "#{SLANG_COMPILER} is missing. Run `rake slang:install`" unless File.exist?(SLANG_COMPILER)

    mkdir_p SHADER_DIR, verbose: false
    sh SLANG_COMPILER, source, *SHADER_STAGES.fetch(source.pathmap("%n").pathmap("%x")),
       *SHADER_TARGET, *SHADER_FLAGS, "-o", output, verbose: false
    if File.read(output).match?(WGSL_REFUSED_ARGUMENT)
      rm output, verbose: false
      abort "#{source}: give a function the values of a Light, not the Light. The native WebGPU refuses it"
    end
    File.write(output, WGSL_PREFIX + File.read(output).gsub(WGSL_USELESS_ATTRIBUTE, ""))
  end
  multitask shaders: output
end

RAY_SOURCES.each do |source|
  output = source.pathmap("#{SHADER_DIR}/%n.metal")
  file output => [__FILE__, source, *shader_includes(source)] do
    abort "#{SLANG_COMPILER} is missing. Run `rake slang:install`" unless File.exist?(SLANG_COMPILER)

    mkdir_p SHADER_DIR, verbose: false
    sh SLANG_COMPILER, source, *RAY_TARGET, *SHADER_FLAGS, "-o", output, verbose: false
    text = File.read(output)
    if text.include?("intersection_params") && !text.sub!(RAY_FLAGS_LINE, RAY_FLAGS_LINE + RAY_FIRST_HIT)
      rm output, verbose: false
      abort "#{source}: slangc writes the flags of a ray in another way, so a shadow ray would not stop at its first hit"
    end
    File.write(output, text)
  end
  multitask shaders: output
end

desc "Compile the shaders to WGSL, and those for rays to Metal"
multitask :shaders

namespace :slang do
  desc "Install the pinned slangc #{SLANG_VERSION}"
  task :install do
    platform = HOST_PLATFORM.delete_suffix("-msvc")
    checksum = SLANG_CHECKSUMS.fetch(platform) { abort "Slang has no pinned release for #{HOST_PLATFORM}" }
    name = "slang-#{SLANG_VERSION}-#{platform}.tar.gz"
    install_archive "https://github.com/shader-slang/slang/releases/download/v#{SLANG_VERSION}/#{name}",
                    checksum, SLANG_DIR
  end
end

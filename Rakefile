# frozen_string_literal: true

require "cgi"
require "erb"
require "open3"
require "rake/clean"
require "rbconfig"
require_relative "game"

Encoding.default_external = Encoding::UTF_8
ENV["RUBYOPT"] = [ENV["RUBYOPT"], "-EUTF-8"].compact.join(" ") unless ENV["RUBYOPT"].to_s.split.include?("-EUTF-8")

HOST_OS = case RbConfig::CONFIG["host_os"]
          when /darwin/ then :macos
          when /linux/ then :linux
          when /mingw|mswin/ then :windows
          else abort "Build on macOS, Linux or Windows"
          end
HOST_CPU = RbConfig::CONFIG["host_cpu"].match?(/arm64|aarch64/) ? "aarch64" : "x86_64"
HOST_PLATFORM = "#{HOST_OS}-#{HOST_CPU}#{"-msvc" if HOST_OS == :windows}".freeze
EXECUTABLE = HOST_OS == :windows ? ".exe" : ""

def odin_root
  output, status = Open3.capture2("odin", "root")
  abort "odin root failed" unless status.success?
  output.strip.tr("\\", "/").chomp("/")
end

def platform_system(platform)
  platform[/\A[a-z]+/].to_sym
end

BUILD_DIR = "build"
HOST_BUILD_DIR = "#{BUILD_DIR}/#{HOST_PLATFORM}".freeze
TOOLS_DIR = ".tools"
ODIN_DIR = "#{TOOLS_DIR}/odin".freeze
ODINFMT_DIR = "#{TOOLS_DIR}/odinfmt".freeze
HOST_PACKAGE = "src/host"
MODULE_PACKAGE = "src/module"
ATLAS_DIR = "#{BUILD_DIR}/atlas".freeze
MATERIALS_DIR = "#{BUILD_DIR}/materials".freeze
GAME_INFO = "#{BUILD_DIR}/game_info/game_info.odin".freeze
ODIN_SOURCES = FileList["src/**/*.odin", "tools/**/*.odin"]

CLOBBER.include(BUILD_DIR)

if HOST_OS == :windows
  ENV["PATH"] = [ODIN_DIR, ODINFMT_DIR].map { |folder| File.expand_path(folder) }.push(ENV.fetch("PATH")).join(File::PATH_SEPARATOR)
end

task default: %i[lint test build]

desc "Install the pinned tools and libraries in #{TOOLS_DIR}"
task setup: [*("odin:install" if HOST_OS == :windows), *%w[slang:install sdl:install miniaudio:install wgpu:install box3d:install hooks:install]]

# frozen_string_literal: true

require "cgi"
require "erb"
require "open3"
require "rake/clean"
require "rbconfig"
require_relative "game"

HOST_OS = case RbConfig::CONFIG["host_os"]
          when /darwin/ then :macos
          when /linux/ then :linux
          when /mingw|mswin/ then :windows
          else abort "Build on macOS, Linux or Windows"
          end
HOST_CPU = RbConfig::CONFIG["host_cpu"].match?(/arm64|aarch64/) ? "aarch64" : "x86_64"
HOST_PLATFORM = "#{HOST_OS}-#{HOST_CPU}#{"-msvc" if HOST_OS == :windows}".freeze
EXECUTABLE = HOST_OS == :windows ? ".exe" : ""

def platform_system(platform)
  platform[/\A[a-z]+/].to_sym
end

BUILD_DIR = "build"
HOST_BUILD_DIR = "#{BUILD_DIR}/#{HOST_PLATFORM}".freeze
TOOLS_DIR = ".tools"
ATLAS_DIR = "#{BUILD_DIR}/atlas".freeze
GAME_INFO_DIR = "#{BUILD_DIR}/game_info".freeze
MATERIALS_DIR = "#{BUILD_DIR}/materials".freeze
BLOOD_SOURCES = FileList["{src,tools}/**/*.blood"].exclude("src/**/vendor/**/*")

CLOBBER.include(BUILD_DIR)

task default: %i[lint test build]

desc "Install the pinned tools and libraries in #{TOOLS_DIR}"
task setup: %w[blood:install slang:install sdl:install miniaudio:install wgpu:install box3d:install hooks:install]

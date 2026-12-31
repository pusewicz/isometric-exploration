# frozen_string_literal: true

MINIAUDIO_VERSION = "0.11.26"
MINIAUDIO_CHECKSUM = "838ba55a21c9142adf7b76bdc4351e5cd8b7ae128f46b25ec25f94ae9969c600"
MINIAUDIO_URL = "https://github.com/mackron/miniaudio/archive/refs/tags/#{MINIAUDIO_VERSION}.tar.gz".freeze
MINIAUDIO_SOURCE_DIR = "#{TOOLS_DIR}/miniaudio-#{MINIAUDIO_VERSION}-source".freeze
MINIAUDIO_BUILD_FILE = "src/engine/audio/miniaudio.c"
MINIAUDIO_COMPILERS = {
  macos: ["clang", "-mmacosx-version-min=#{MACOS_MINIMUM_VERSION}"],
  linux: %w[cc -fPIC]
}.freeze

def miniaudio_directory(platform)
  "#{TOOLS_DIR}/miniaudio-#{MINIAUDIO_VERSION}-#{platform}"
end

def miniaudio_library(platform)
  "#{miniaudio_directory(platform)}/#{platform == WINDOWS_PLATFORM ? "miniaudio.lib" : "libminiaudio.a"}"
end

def miniaudio_current?(platform)
  library = miniaudio_library(platform)
  File.exist?(library) && File.mtime(library) >= File.mtime(MINIAUDIO_BUILD_FILE)
end

def miniaudio_build_commands(platform)
  install_archive MINIAUDIO_URL, MINIAUDIO_CHECKSUM, MINIAUDIO_SOURCE_DIR, "--strip-components=1"
  library = miniaudio_library(platform)
  object = "#{BUILD_DIR}/work/miniaudio-#{platform}.o"
  mkdir_p File.dirname(object), verbose: false
  update_file "#{MINIAUDIO_SOURCE_DIR}/miniaudio.h", "#{miniaudio_directory(platform)}/miniaudio.h"
  if platform == WINDOWS_PLATFORM
    return [["cl.exe", "/nologo", "/O2", "/MT", "/fp:precise", "/I", MINIAUDIO_SOURCE_DIR, "/c", MINIAUDIO_BUILD_FILE, "/Fo#{object}"],
            ["lib.exe", "/nologo", "/out:#{library}", object]]
  end
  [
    [*MINIAUDIO_COMPILERS.fetch(platform_system(platform)), "-O2", "-ffp-contract=off", "-I", MINIAUDIO_SOURCE_DIR, "-c",
     MINIAUDIO_BUILD_FILE, "-o", object],
    ["ar", "rcs", library, object]
  ]
end

namespace :miniaudio do
  desc "Build the pinned static miniaudio #{MINIAUDIO_VERSION}"
  task :install do
    load_visual_studio
    miniaudio_build_commands(HOST_PLATFORM).each { |command| sh(*command) }
  end
end

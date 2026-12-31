# frozen_string_literal: true

SDL_VERSION = "3.4.22"
SDL_CHECKSUM = "60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427"
SDL_URL = "https://github.com/libsdl-org/SDL/releases/download/release-#{SDL_VERSION}/SDL3-#{SDL_VERSION}.tar.gz".freeze
SDL_SOURCE_DIR = "#{TOOLS_DIR}/sdl-#{SDL_VERSION}-source".freeze
SDL_CMAKE_FLAGS = %w[
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_LIBDIR=lib -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST_LIBRARY=OFF
  -DSDL_CAMERA=OFF -DSDL_SENSOR=OFF -DSDL_RENDER=OFF
].freeze
SDL_PLATFORM_FLAGS = {
  macos: ["-DCMAKE_OSX_DEPLOYMENT_TARGET=#{MACOS_MINIMUM_VERSION}"],
  linux: [],
  windows: ["-DCMAKE_C_COMPILER=cl", "-DCMAKE_CXX_COMPILER=cl", "-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded",
                   *%w[C CXX].map { |language| "-DCMAKE_#{language}_FLAGS=/DWIN32 /D_WINDOWS /d1trimfile:#{File.expand_path(SDL_SOURCE_DIR).tr("/", "\\")}" }]
}.freeze

def sdl_directory(platform)
  "#{TOOLS_DIR}/sdl-#{SDL_VERSION}-#{platform}"
end

def sdl_source
  install_archive SDL_URL, SDL_CHECKSUM, SDL_SOURCE_DIR, "--strip-components=1"
  SDL_SOURCE_DIR
end

def sdl_build_commands(platform)
  work = "#{BUILD_DIR}/work/sdl-#{platform}"
  [
    ["cmake", "-S", sdl_source, "-B", work, "-G", "Ninja", *SDL_CMAKE_FLAGS, *SDL_PLATFORM_FLAGS.fetch(platform_system(platform))],
    ["cmake", "--build", work],
    ["cmake", "--install", work, "--prefix", sdl_directory(platform)]
  ]
end

def sdl_library(platform)
  "#{sdl_directory(platform)}/lib/#{platform == WINDOWS_PLATFORM ? "SDL3-static.lib" : "libSDL3.a"}"
end

namespace :sdl do
  desc "Build the pinned static SDL #{SDL_VERSION}"
  task :install do
    load_visual_studio
    sdl_build_commands(HOST_PLATFORM).each { |command| sh(*command) }
  end
end

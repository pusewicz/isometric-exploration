# frozen_string_literal: true

WGPU_VERSION = "29.0.1.1"
WGPU_RELEASES = {
  "macos-aarch64" => ["macos-aarch64", "a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e"],
  "linux-x86_64" => ["linux-x86_64", "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a"],
  "linux-aarch64" => ["linux-aarch64", "015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a"],
  "windows-x86_64" => ["windows-x86_64-gnu", "d471e3614733c1d4ddd61bfd19868356477d0d37bf531bf8c6cb64a7f579bd2a"],
  "windows-x86_64-msvc" => ["windows-x86_64-msvc", "7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132"]
}.freeze
WGPU_LIBRARIES = {
  "macos-aarch64" => "lib/wgpu-macos-aarch64-release/lib/libwgpu_native.a",
  "linux-x86_64" => "lib/wgpu-linux-x86_64-release/lib/libwgpu_native.a",
  "linux-aarch64" => "lib/wgpu-linux-aarch64-release/lib/libwgpu_native.a",
  "windows-x86_64" => "lib/wgpu-windows-x86_64-msvc-release/lib/wgpu_native.lib",
  "windows-x86_64-msvc" => "lib/wgpu-windows-x86_64-msvc-release/lib/wgpu_native.lib"
}.freeze

def wgpu_directory(platform)
  "#{TOOLS_DIR}/wgpu-#{WGPU_VERSION}-#{platform}"
end

def wgpu_library(platform)
  "#{wgpu_directory(platform)}/wgpu/#{WGPU_LIBRARIES.fetch(platform)}"
end

def copy_wgpu_bindings(directory)
  root = "#{odin_root}/vendor/wgpu"
  version = File.read("#{root}/wgpu_native_types.odin")[/BINDINGS_VERSION_STRING :: "([^"]+)"/, 1]
  abort "Odin has bindings for wgpu #{version}, and the pinned library is #{WGPU_VERSION}" if version != WGPU_VERSION

  mkdir_p directory, verbose: false
  cp FileList["#{root}/*.odin"], directory, verbose: false
end

def install_wgpu(platform)
  library = wgpu_library(platform)
  copy_wgpu_bindings "#{wgpu_directory(platform)}/wgpu"
  headers = "#{wgpu_directory(platform)}/include"
  return if File.exist?(library) && File.directory?(headers)

  name, checksum = WGPU_RELEASES.fetch(platform) { abort "wgpu has no pinned release for #{platform}" }
  source = "#{wgpu_directory(platform)}-source"
  install_archive "https://github.com/gfx-rs/wgpu-native/releases/download/v#{WGPU_VERSION}/wgpu-#{name}-release.zip", checksum, source
  mkdir_p File.dirname(library), verbose: false
  mv "#{source}/lib/#{platform == WINDOWS_NATIVE_PLATFORM ? "wgpu_native.lib" : "libwgpu_native.a"}", library, verbose: false
  rm_rf headers, verbose: false
  mv "#{source}/include", headers, verbose: false
  rm_rf source, verbose: false
end

def wgpu_flags(platform)
  ["-collection:webgpu=#{wgpu_directory(platform)}"]
end

def check_wgpu(platform)
  abort "wgpu is missing. Run `rake wgpu:install`" unless File.exist?(wgpu_library(platform))
end

namespace :wgpu do
  desc "Install the pinned static wgpu #{WGPU_VERSION}"
  task :install do
    install_wgpu HOST_PLATFORM
  end
end

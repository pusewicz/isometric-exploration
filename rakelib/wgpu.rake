# frozen_string_literal: true

WGPU_VERSION = "29.0.1.1"
WGPU_RELEASES = {
  "macos-aarch64" => ["macos-aarch64", "a5797a37b1adf720bcd5dcffb291edbbd5b7b14be0a3874c28e6393a655a7a3e"],
  "linux-x86_64" => ["linux-x86_64", "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a"],
  "linux-aarch64" => ["linux-aarch64", "015fcdf1dbae82e614a783cc38017e5399ae0927a889fe9b69c9b664bc61b47a"],
  "windows-x86_64-msvc" => ["windows-x86_64-msvc", "7e67d7445c42aeb85e30f88930fd8d7d83ee769e3390aeb1ada75ebf3cf78132"]
}.freeze

def wgpu_directory(platform)
  "#{TOOLS_DIR}/wgpu-#{WGPU_VERSION}-#{platform}"
end

def wgpu_library(platform)
  "#{wgpu_directory(platform)}/lib/#{platform == WINDOWS_PLATFORM ? "wgpu_native.lib" : "libwgpu_native.a"}"
end

def install_wgpu(platform)
  name, checksum = WGPU_RELEASES.fetch(platform) { abort "wgpu has no pinned release for #{platform}" }
  install_archive "https://github.com/gfx-rs/wgpu-native/releases/download/v#{WGPU_VERSION}/wgpu-#{name}-release.zip", checksum, wgpu_directory(platform)
end

namespace :wgpu do
  desc "Install the pinned static wgpu #{WGPU_VERSION}"
  task :install do
    install_wgpu HOST_PLATFORM
  end
end

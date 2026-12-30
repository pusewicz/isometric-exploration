# frozen_string_literal: true

MOLD_VERSION = "3.1.0"
MOLD_CHECKSUM = "32602187f7f472116b528c996ff0f2b6ec86c0f63f2fc0aeb166e5006ac4ba30"
MOLD_DIR = "#{TOOLS_DIR}/mold".freeze

namespace :mold do
  desc "Install the pinned mold #{MOLD_VERSION} for macOS in #{MOLD_DIR}, for a computer without mold"
  task :install do
    abort "This mold is for macos-aarch64" unless HOST_PLATFORM == "macos-aarch64"
    install_archive "https://github.com/rui314/mold/releases/download/v#{MOLD_VERSION}/mold-#{MOLD_VERSION}-arm64-macos.tar.gz",
                    MOLD_CHECKSUM, MOLD_DIR, "--strip-components=1"
  end
end

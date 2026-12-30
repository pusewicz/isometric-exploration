# frozen_string_literal: true

ODIN_MACOS_CHECKSUM = "01f5c5149b86472ada5637d78bd8f21d65ff33c50039516bcc6358f321c138a1"

def pinned_linux_odin
  text = File.read("packaging/linux/Dockerfile")
  %w[ODIN_URL ODIN_CHECKSUM].map { |name| text[/^ARG #{name}=(\S+)/, 1] || abort("The Dockerfile has no #{name}") }
end

def pinned_odin
  url, checksum = pinned_linux_odin
  case HOST_PLATFORM
  when "linux-x86_64" then [url, checksum]
  when "macos-aarch64" then [url.sub("linux-amd64", "macos-arm64"), ODIN_MACOS_CHECKSUM]
  else abort "There is no pinned Odin for #{HOST_PLATFORM}"
  end
end

namespace :odin do
  desc "Install the pinned Odin in #{ODIN_DIR}, for a computer without Odin; on Windows also odinfmt"
  task :install do
    HOST_OS == :windows ? install_windows_odin : install_archive(*pinned_odin, ODIN_DIR, "--strip-components=1")
  end
end

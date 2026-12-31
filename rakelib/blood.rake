# frozen_string_literal: true

BLOOD_DIR = "#{TOOLS_DIR}/blood".freeze
BLOOD_VERSION = File.read("workspace.blood")[/toolchain: "([^"]+)"/, 1] || abort("workspace.blood has no toolchain")
BLOOD_CHECKSUMS = {
  "linux-x86_64" => ["linux-x86_64", "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b"],
  "linux-aarch64" => ["linux-arm64", "657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce"],
  "macos-aarch64" => ["macos-arm64", "67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1"],
}.freeze
BLOOD_PACKAGES = FileList["{src,src/engine,tools}/*/package.blood"].map { |path| File.dirname(path) }
BLOOD_BUILD_DIR = "#{HOST_BUILD_DIR}/blood".freeze

def blood(*arguments)
  program = "#{BLOOD_DIR}/blood"
  abort "There is no Blood. Run: rake blood:install" unless File.exist?(program)
  sh File.expand_path(program), *arguments
end

def blood_program(name, entry = "#{name}.main")
  program = "#{BLOOD_BUILD_DIR}/#{name}"
  mkdir_p BLOOD_BUILD_DIR, verbose: false
  blood "build", entry, "-o", program
  program
end

namespace :blood do
  desc "Install the pinned Blood in #{BLOOD_DIR}"
  task :install do
    host, checksum = BLOOD_CHECKSUMS[HOST_PLATFORM] || abort("There is no pinned Blood for #{HOST_PLATFORM}")
    archive = "blood-#{BLOOD_VERSION}-#{host}.tar.gz"
    install_archive("https://github.com/anomalyco/blood/releases/download/v#{BLOOD_VERSION}/#{archive}", checksum, BLOOD_DIR)
  end

  desc "Check the types and the packages of the Blood code"
  task :check do
    blood "check", *BLOOD_PACKAGES
  end

  desc "Run the tests of the Blood code"
  task :test do
    blood "test", *BLOOD_PACKAGES
  end

  desc "Play SEEDS games with the Blood rules; the hash must be the one of rake playtest"
  task :playtest do
    sh blood_program("playtest"), ENV.fetch("SEEDS", "100")
  end

  desc "Build and run the Blood server (PORT, SEED, HOUR)"
  task :server do
    options = { "--port" => ENV["PORT"], "--seed" => ENV["SEED"], "--hour" => ENV["HOUR"] }.compact
    sh blood_program("server"), *options.flatten
  end

  desc "Send COUNT Blood bots to JOIN=host:port for SECONDS"
  task :bots do
    program = blood_program("visitor")
    join = ENV.fetch("JOIN", "localhost:8020")
    bots = Array.new(ENV.fetch("COUNT", "8").to_i) do |index|
      spawn(program, "--join", join, "--name", "Bot #{index + 1}", "--seconds", ENV.fetch("SECONDS", "20"), "--talk", "5")
    end
    failed = bots.count { |bot| !Process.wait2(bot).last.success? }
    abort "#{failed} of #{bots.length} bots failed" if failed.positive?
  end
end

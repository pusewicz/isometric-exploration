# frozen_string_literal: true

require "digest"
require "json"
require "resolv"

SERVER_BINARY = "#{HOST_BUILD_DIR}/release/#{GAME.fetch(:id)}-server#{EXECUTABLE}".freeze
SERVER_DEFAULT_PORT = Integer(blood_constant("src/shared/settings.blood", "SERVER_DEFAULT").delete_prefix("localhost:"))
SERVER_PORT = Integer(ENV.fetch("PORT", SERVER_DEFAULT_PORT))
PROTOCOL_FILE = "src/protocol/camp.proto"
PROTOCOL_SAMPLES = "src/protocol/samples"
BOT_BINARY = "#{HOST_BUILD_DIR}/release/#{GAME.fetch(:id)}-bot#{EXECUTABLE}".freeze
BOT_START_SECONDS = 0.01
LOAD_DIR = "#{BUILD_DIR}/load".freeze
LOAD_LONGEST_GAP_MS = 250
LOAD_PLAYERS = HOST_OS == :windows ? 255 : 256
MUSL_URL = "http://deb.debian.org/debian/pool/main"
MUSL_PACKAGES = {
  "amd64" => { "m/musl/musl-dev_1.2.3-1" => "7c34f29a0c1aa12f6da1d25ed6de6fe6bbd9e048ee76b3dcb88c5e51fb65507f",
               "g/gcc-12/libgcc-12-dev_12.2.0-14+deb12u1" => "d720259380a84f2ffc6fe516eff5cbe9c8a005138e8d6a5748747ba4b3404a82" },
  "arm64" => { "m/musl/musl-dev_1.2.3-1" => "55c2ca4bc3041c8ed8ac7dc3ef6080d9551a21650568b2fd7610b59eaf98a4f4",
               "g/gcc-12/libgcc-12-dev_12.2.0-14+deb12u1" => "c83d28b7c3397c25f15ae17783fce78716a3d7cd415940940cc2af8dc4db8d6d" }
}.freeze
MUSL_START_FILES = %w[crtbeginT.o crtend.o libgcc.a libgcc_eh.a].freeze
SERVER_LINUX_FOLDERS = { "arm64" => "linux-aarch64", "amd64" => "linux-x86_64" }.freeze
TOGETHER_DIR = "#{BUILD_DIR}/together".freeze
TOGETHER_FRAMES = 1200
CLIENT_SAMPLES = %w[hello walk say].freeze
TUNNEL_LOG = "#{BUILD_DIR}/tunnel.log".freeze
TUNNEL_SECONDS = 30
TUNNEL_NAME_SECONDS = 900
FLY_DIR = "#{BUILD_DIR}/fly".freeze
FLY_SIZE = "shared-cpu-1x"
FLY_FILES = %w[Dockerfile fly.toml server].freeze
FLY_DOMAIN = ".fly.dev"
FLYCTL_VERSION = "0.5.45"
FLYCTL_CHECKSUM = "e0085b27f106b814b3a11105619212332db7afd5c5e707e91906cbc0dddc24f5"
FLYCTL_DIR = "#{TOOLS_DIR}/flyctl-#{FLYCTL_VERSION}-linux-x86_64".freeze
SERVER_ANSWER = "426"
SERVER_ANSWER_ATTEMPTS = 12
SERVER_ANSWER_SECONDS = 5

def install_musl(architecture)
  directory = "#{TOOLS_DIR}/musl-#{architecture}"
  return directory if File.directory?(directory)

  staged = "#{directory}.staged"
  rm_rf staged, verbose: false
  mkdir_p staged, verbose: false
  MUSL_PACKAGES.fetch(architecture).each do |name, checksum|
    archive = "#{staged}/package.deb"
    puts "Downloading #{File.basename(name)}"
    sh "curl", "--fail", "--silent", "--show-error", "--location", "--output", archive, "#{MUSL_URL}/#{name}_#{architecture}.deb", verbose: false
    abort "The checksum of #{name} is wrong" unless Digest::SHA256.file(archive).hexdigest == checksum
    sh "ar", "x", "package.deb", "data.tar.xz", chdir: staged, verbose: false
    sh "tar", "-xJf", "data.tar.xz", chdir: staged, verbose: false
    rm ["#{staged}/data.tar.xz", archive], verbose: false
  end
  libraries = Dir["#{staged}/usr/lib/*-linux-musl"].first
  cp MUSL_START_FILES.map { |name| Dir["#{staged}/usr/lib/gcc/*/12/#{name}"].first }, libraries, verbose: false
  mv staged, directory, verbose: false
  directory
end

def build_linux_server(architecture)
  folder = SERVER_LINUX_FOLDERS.fetch(architecture) { abort "ARCH must be one of: #{SERVER_LINUX_FOLDERS.keys.join(", ")}" }
  binary = "#{BUILD_DIR}/#{folder}/server/#{GAME.fetch(:id)}-server"
  build_program "server.main", binary, "--target", "#{folder.delete_prefix("linux-")}-unknown-linux-musl",
                environment: { "BLOOD_MUSL_SYSROOT" => File.expand_path(install_musl(architecture)) }
  check_private_paths binary
  puts binary
  binary
end

def write_fly_files
  players = blood_number("src/protocol/protocol.blood", "MAX_PLAYERS")
  connections = players + Integer(blood_constant("src/server/server.blood", "MAX_CONNECTIONS")[/\Aprotocol\.MAX_PLAYERS \+ (\d+)\z/, 1])
  values = { port: SERVER_DEFAULT_PORT, size: ENV.fetch("SIZE", FLY_SIZE), players:, connections: }
  mkdir_p FLY_DIR, verbose: false
  cp build_linux_server("amd64"), "#{FLY_DIR}/server", verbose: false
  cp "packaging/fly/Dockerfile", FLY_DIR, verbose: false
  File.write("#{FLY_DIR}/fly.toml", ERB.new(File.read("packaging/fly/fly.toml.erb")).result_with_hash(values))
end

def fly_app
  ENV.fetch("APP") do
    File.read("web/page.js")[/^const PUBLIC_SERVER = "([a-z0-9-]+)#{Regexp.escape(FLY_DOMAIN)}"/, 1] or abort "The server of the page is not on Fly.io. Set APP"
  end
end

def fly_command
  File.exist?("#{FLYCTL_DIR}/flyctl") ? File.expand_path("#{FLYCTL_DIR}/flyctl") : "fly"
end

def fly_label
  missing = FLY_FILES.reject { |name| File.exist?("#{FLY_DIR}/#{name}") }
  abort "#{FLY_DIR} has no #{missing.join(", ")}. Run `rake server:files`" if missing.any?
  "server-#{Digest::SHA256.hexdigest(FLY_FILES.map { |name| Digest::SHA256.file("#{FLY_DIR}/#{name}").hexdigest }.join)[0, 16]}"
end

def fly_runs?(app, label)
  output, status = Open3.capture2(fly_command, "machine", "list", "--app", app, "--json")
  abort "Fly.io does not tell the machines of #{app}" unless status.success?
  machines = JSON.parse(output)
  machines.any? && machines.all? { |machine| machine.dig("image_ref", "tag") == label }
end

def wait_for_server(host)
  answer = nil
  SERVER_ANSWER_ATTEMPTS.times do
    answer, = Open3.capture2("curl", "--silent", "--output", File::NULL, "--write-out", "%{http_code}", "--max-time", SERVER_ANSWER_SECONDS.to_s, "https://#{host}/")
    return if answer == SERVER_ANSWER
    sleep SERVER_ANSWER_SECONDS
  end
  abort "#{host} does not answer as the server does: #{answer} and not #{SERVER_ANSWER}"
end

def docker_address
  return ENV["DOCKER_HOST"] unless ENV["DOCKER_HOST"].to_s.empty?

  address, status = Open3.capture2("docker", "context", "inspect", "--format", "{{.Endpoints.docker.Host}}")
  abort "Docker does not tell its address. Set DOCKER_HOST" unless status.success? && !address.strip.empty?
  address.strip
end

def wait_for_name(host)
  servers = Resolv::DNS.open { |dns| dns.getresources(host[/[^.]+\.com\z/], Resolv::DNS::Resource::IN::NS).flat_map { |server| dns.getresources(server.name, Resolv::DNS::Resource::IN::A).map { |record| record.address.to_s } } }
  finish = Time.now + TUNNEL_NAME_SECONDS
  Resolv::DNS.open(nameserver: servers) do |dns|
    until dns.getresources(host, Resolv::DNS::Resource::IN::A).any?
      return false if Time.now > finish
      sleep 2
    end
  end
  true
end

def protocol_bytes(sample)
  message = CLIENT_SAMPLES.include?(File.basename(sample, ".txtpb")) ? "ClientMessage" : "ServerMessage"
  bytes, errors, status = Open3.capture3("protoc", "--encode=dry_fathom.#{message}", PROTOCOL_FILE, stdin_data: File.read(sample), binmode: true)
  abort "protoc failed for #{sample}: #{errors}" unless status.success?
  bytes
end

def stop_process(pid)
  Process.kill(HOST_OS == :windows ? "KILL" : "TERM", pid)
end

def free_port
  TCPServer.open("127.0.0.1", 0) { |socket| socket.addr[1] }
end

def run_bots(address, count, seconds)
  rm_rf LOAD_DIR, verbose: false
  mkdir_p LOAD_DIR, verbose: false
  finish = Time.now + seconds + count * BOT_START_SECONDS
  stay = ENV["STAY"] ? ["--stay", ENV["STAY"]] : []
  talk = ENV["TALK"] ? ["--talk", ENV["TALK"]] : []
  bots = Array.new(count) do |index|
    sleep BOT_START_SECONDS
    Process.spawn(BOT_BINARY, "--join", address, "--name", "Bot #{index + 1}", "--seconds", (finish - Time.now).ceil.to_s, *stay, *talk,
                  %i[out err] => "#{LOAD_DIR}/bot_#{index + 1}.log")
  end
  failed = bots.each_index.reject { |index| Process.wait2(bots[index]).last.success? }
  reports = FileList["#{LOAD_DIR}/bot_*.log"].map { |path| File.read(path).scan(/(\w+) ([\d.]+)/).to_h.transform_values(&:to_f) }
  reports.select! { |report| report["snapshots"] }
  failed.first(3).each { |index| puts File.read("#{LOAD_DIR}/bot_#{index + 1}.log") }
  abort "No bot finished" if reports.empty?
  gaps = reports.map { |report| report["longest"] }.sort
  puts format("%d of %d bots finished, %d joins, %d orders, %d steps", reports.size, count, *%w[joins orders moves].map { |key| reports.sum { |report| report[key] } })
  puts format("%d messages said, each bot heard %.0f", reports.sum { |report| report["says"] }, reports.sum { |report| report["heard"] } / reports.size) if ENV["TALK"]
  puts format("each bot received %.1f KB/s", reports.sum { |report| report["bytes"] } / reports.size / seconds / 1000)
  puts format("longest time between two snapshots: half of the bots below %.0f ms, all below %.0f ms", gaps[gaps.size / 2], gaps.last)
  [failed.size, gaps.last, reports.count { |report| report["moves"] < 2 }]
end

desc "Build the multiplayer server and run it (PORT, SEED, HOUR)"
task server: "server:build" do
  sh SERVER_BINARY, *game_options(port: SERVER_PORT, seed: ENV.fetch("SEED", "0"), hour: ENV["HOUR"])
rescue Interrupt
  puts
end

namespace :server do
  desc "Build the multiplayer server"
  task :build do
    build_program "server.main", SERVER_BINARY
  end

  desc "Send bots to a server, one process for each (JOIN, COUNT, SECONDS, STAY: seconds until a bot leaves and joins again, TALK: seconds until a bot says something again)"
  task bots: "server:bot" do
    failed, = run_bots(ENV.fetch("JOIN", "localhost:#{SERVER_PORT}"), Integer(ENV.fetch("COUNT", "32")), Integer(ENV.fetch("SECONDS", "60")))
    abort "#{failed} bots failed. See #{LOAD_DIR}" if failed.positive?
  end

  task :bot do
    build_program "visitor.main", BOT_BINARY
  end

  desc "Measure the rules, the messages and the frame with a full camp, without a network"
  task speed: :generated do
    sh build_tool("crowd")
  end

  desc "Start a server, fill it with bots and measure it (COUNT, SECONDS, STAY, TALK)"
  task load: ["server:build", "server:bot"] do
    port = free_port
    log = "#{BUILD_DIR}/load_server.log"
    server = Process.spawn(SERVER_BINARY, "--port", port.to_s, "--seed", "3", %i[out err] => log)
    sleep 0.5
    failed, gap, idle = run_bots("localhost:#{port}", Integer(ENV.fetch("COUNT", LOAD_PLAYERS)), Integer(ENV.fetch("SECONDS", "40")))
    puts File.readlines(log).grep(/ tick /).map { |line| line[/\d+ players.*/] }
    faults = []
    faults << "#{failed} bots failed" if failed.positive?
    faults << "#{idle} bots did not walk" if idle.positive?
    faults << "A bot waited #{gap.round} ms for a snapshot. The limit is #{LOAD_LONGEST_GAP_MS} ms" if gap > LOAD_LONGEST_GAP_MS
    abort faults.join("\n") if faults.any?
  ensure
    stop_process server if server
  end

  desc "Build the multiplayer server for Linux, as one file without dependencies (ARCH=arm64 or amd64, default both)"
  task :linux do
    architectures = ENV["ARCH"] ? [ENV["ARCH"]] : SERVER_LINUX_FOLDERS.keys
    architectures.each { |architecture| build_linux_server architecture }
  end

  desc "Write the server and its settings for Fly.io to #{FLY_DIR} (SIZE)"
  task :files do
    write_fly_files
  end

  desc "Build the container image of the server for Fly.io, without a deploy; needs Docker"
  task image: :files do
    sh "docker", "build", "--quiet", "--platform", "linux/amd64", "--tag", container_image(:fly), FLY_DIR
  end

  desc "Install the pinned flyctl #{FLYCTL_VERSION} for Linux, for a computer without it"
  task :flyctl do
    abort "This flyctl is for linux-x86_64" unless HOST_PLATFORM == "linux-x86_64"
    install_archive "https://github.com/superfly/flyctl/releases/download/v#{FLYCTL_VERSION}/flyctl_#{FLYCTL_VERSION}_Linux_x86_64.tar.gz", FLYCTL_CHECKSUM, FLYCTL_DIR
  end

  desc "Deploy the files in #{FLY_DIR} to the Fly.io app APP (REGION), if it does not run them; this costs money, and disconnects all players"
  task :upload do
    app = fly_app
    label = fly_label
    region = ENV["REGION"] ? ["--primary-region", ENV["REGION"]] : []
    if fly_runs?(app, label)
      puts "#{app} already runs #{label}. The players stay connected"
    else
      chmod 0o755, "#{FLY_DIR}/server", verbose: false
      sh({ "DOCKER_HOST" => docker_address }, fly_command, "deploy", "--app", app, *region, "--image-label", label, "--ha=false", "--local-only", "--yes", chdir: FLY_DIR)
    end
    wait_for_server "#{app}#{FLY_DOMAIN}"
    puts "Join with #{app}#{FLY_DOMAIN}"
  end

  desc "Build the server and deploy it to the Fly.io app APP (REGION, SIZE), if it changed; this costs money, and disconnects all players"
  task deploy: %i[files upload]

  desc "Start a server and the page, and open both to the internet with a Cloudflare quick tunnel until Ctrl-C (SEED); needs cloudflared"
  task tunnel: ["server:build", "web:build"] do
    $stdout.sync = true
    abort "cloudflared is missing. Install it with `brew install cloudflared`" unless system("cloudflared", "--version", out: File::NULL)
    port = free_port
    pages = TCPServer.new("127.0.0.1", 0)
    Thread.new { loop { Thread.new(pages.accept) { |client| web_answer(client, port) } } }
    server = Process.spawn(SERVER_BINARY, "--port", port.to_s, "--seed", ENV.fetch("SEED", "0"))
    tunnel = Process.spawn("cloudflared", "--config", File::NULL, "tunnel", "--no-autoupdate", "--url", "http://127.0.0.1:#{pages.addr[1]}", %i[out err] => TUNNEL_LOG)
    finish = Time.now + TUNNEL_SECONDS
    until (text = File.read(TUNNEL_LOG)).include?("Registered tunnel connection")
      abort "The tunnel did not open. See #{TUNNEL_LOG}" if Time.now > finish || Process.wait(tunnel, Process::WNOHANG)
      sleep 0.2
    end
    host = text[%r{https://([a-z0-9-]+\.trycloudflare\.com)}, 1] or abort "The tunnel has no address. See #{TUNNEL_LOG}"
    puts "The tunnel is open. Cloudflare needs up to some minutes to publish its name"
    wait_for_name(host) or abort "Cloudflare did not publish #{host} in #{TUNNEL_NAME_SECONDS} seconds. Try again"
    puts "", "Open this link in a browser, or paste it as the server in the desktop game:", "https://#{host}/?server=#{host}", ""
    Process.wait server
  rescue Interrupt
    puts
  ensure
    [server, tunnel].compact.each { |process| stop_process process rescue nil }
  end

  desc "Write the sample messages of the protocol again; needs protoc"
  task :samples do
    FileList["#{PROTOCOL_SAMPLES}/*.txtpb"].each { |sample| File.binwrite(sample.ext(".bin"), protocol_bytes(sample)) }
  end

  desc "Play on a real server with two pages in Chrome and one window of the desktop game; needs an unlocked display (PLAYWRIGHT)"
  task check: ["server:build", "build:release", "web:build"] do
    library = ENV["PLAYWRIGHT"] || Dir[File.expand_path("~/.npm/_npx/*/node_modules/playwright/index.mjs")].max
    abort "Playwright is missing. Set PLAYWRIGHT to its index.mjs" unless library
    rm_rf TOGETHER_DIR, verbose: false
    mkdir_p TOGETHER_DIR, verbose: false
    port = free_port
    pages = TCPServer.new("127.0.0.1", 0)
    Thread.new { loop { Thread.new(pages.accept) { |client| web_answer(client, port) } } }
    log = "#{TOGETHER_DIR}/server.log"
    server = Process.spawn(SERVER_BINARY, "--port", port.to_s, "--seed", "3", %i[out err] => log)
    sleep 0.5
    window = Process.spawn(host_binary(:release), *game_options(join: "localhost:#{port}", name: "Cy", person: "Lamplighter", mute: true,
                                                                       data: "#{TOGETHER_DIR}/data", frames: TOGETHER_FRAMES), %i[out err] => "#{TOGETHER_DIR}/window.log")
    browser = system("node", "tools/web/together.mjs", library, "http://localhost:#{pages.addr[1]}", "http://localhost:#{pages.addr[1]}", TOGETHER_DIR)
    desktop = Process.wait2(window).last.success?
    sleep 0.5
    text = File.read(log)
    faults = []
    faults << "The browser failed" unless browser
    faults << "The desktop game failed. See #{TOGETHER_DIR}/window.log" unless desktop
    faults << "Not all players joined and left:\n#{text}" unless text.scan("joined").size == 3 && text.scan("left").size == 3
    faults << "The second Ada was not refused" unless text.include?("Name_Taken")
    abort faults.join("\n") if faults.any?
    puts "Three players met. See the pictures in #{TOGETHER_DIR}"
  ensure
    stop_process server if server
  end
end

# frozen_string_literal: true

require "resolv"

SERVER_PACKAGE = "src/server"
SERVER_BINARY = "#{HOST_BUILD_DIR}/release/#{GAME.fetch(:id)}-server".freeze
SERVER_TARGETS = %w[darwin_arm64 linux_arm64 linux_amd64].freeze
SERVER_DEFAULT_PORT = Integer(File.read("src/shared/settings.odin")[/^SERVER_DEFAULT :: "localhost:(\d+)"/, 1])
SERVER_PORT = Integer(ENV.fetch("PORT", SERVER_DEFAULT_PORT))
PROTOCOL_FILE = "src/protocol/camp.proto"
PROTOCOL_SAMPLES = "src/protocol/samples"
BOT_PACKAGE = "src/visitor"
BOT_BINARY = "#{HOST_BUILD_DIR}/release/#{GAME.fetch(:id)}-bot".freeze
BOT_START_SECONDS = 0.01
LOAD_DIR = "#{BUILD_DIR}/load".freeze
LOAD_LONGEST_GAP_MS = 250
SERVER_LINUX_FOLDERS = { "arm64" => "linux-aarch64", "amd64" => "linux-x86_64" }.freeze
TOGETHER_DIR = "#{BUILD_DIR}/together".freeze
TOGETHER_FRAMES = 1200
CLIENT_SAMPLES = %w[hello walk say].freeze
TUNNEL_LOG = "#{BUILD_DIR}/tunnel.log".freeze
TUNNEL_SECONDS = 30
TUNNEL_NAME_SECONDS = 900
FLY_DIR = "#{BUILD_DIR}/fly".freeze
FLY_SIZE = "shared-cpu-1x"

def build_linux_server(architecture)
  folder = SERVER_LINUX_FOLDERS.fetch(architecture) { abort "ARCH must be one of: #{SERVER_LINUX_FOLDERS.keys.join(", ")}" }
  platform = "linux/#{architecture}"
  binary = "#{BUILD_DIR}/#{folder}/release/#{GAME.fetch(:id)}-server"
  object = "#{binary}.o"
  image = container_image("server-#{architecture}")
  mkdir_p File.dirname(binary), verbose: false
  sh "odin", "build", SERVER_PACKAGE, "-target:linux_#{architecture}", "-build-mode:obj", "-use-single-module", "-out:#{object}",
     *CONFIG_FLAGS.fetch(:release), *ENGINE_FLAGS, *MATH_FLAGS, *VET_FLAGS
  sh "docker", "build", "--quiet", "--platform", platform, "--tag", image, "packaging/server"
  sh "docker", "run", "--rm", "--platform", platform, "--volume", "#{Dir.pwd}:/game", image, "gcc", "-static", "-s", "-o", binary, object, "-lm"
  rm object, verbose: false
  check_private_paths binary
  puts binary
end

def write_fly_files
  players = Integer(File.read("src/protocol/protocol.odin")[/^MAX_PLAYERS :: (\d+)/, 1])
  connections = players + Integer(File.read("#{SERVER_PACKAGE}/server.odin")[/^MAX_CONNECTIONS :: protocol\.MAX_PLAYERS \+ (\d+)/, 1])
  values = { port: SERVER_DEFAULT_PORT, size: ENV.fetch("SIZE", FLY_SIZE), players:, connections: }
  mkdir_p FLY_DIR, verbose: false
  build_linux_server "amd64"
  cp "#{BUILD_DIR}/#{SERVER_LINUX_FOLDERS.fetch("amd64")}/release/#{GAME.fetch(:id)}-server", "#{FLY_DIR}/server", verbose: false
  cp "packaging/fly/Dockerfile", FLY_DIR, verbose: false
  File.write("#{FLY_DIR}/fly.toml", ERB.new(File.read("packaging/fly/fly.toml.erb")).result_with_hash(values))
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

def build_server_tool(package, output)
  mkdir_p File.dirname(output), verbose: false
  sh "odin", "build", package, "-out:#{output}", *CONFIG_FLAGS.fetch(:release), *ENGINE_FLAGS, *MATH_FLAGS, *VET_FLAGS, *HOST_FLAGS, *link_flags
end

def free_port
  TCPServer.open("127.0.0.1", 0) { |socket| socket.addr[1] }
end

def run_bots(address, count, seconds)
  rm_rf LOAD_DIR, verbose: false
  mkdir_p LOAD_DIR, verbose: false
  finish = Time.now + seconds + count * BOT_START_SECONDS
  stay = ENV["STAY"] ? ["-stay:#{ENV["STAY"]}"] : []
  talk = ENV["TALK"] ? ["-talk:#{ENV["TALK"]}"] : []
  bots = Array.new(count) do |index|
    sleep BOT_START_SECONDS
    Process.spawn(BOT_BINARY, "-join:#{address}", "-name:Bot #{index + 1}", "-seconds:#{(finish - Time.now).ceil}", *stay, *talk,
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

desc "Build the multiplayer server and run it (PORT, SEED)"
task server: "server:build" do
  sh SERVER_BINARY, "-port:#{SERVER_PORT}", "-seed:#{ENV.fetch("SEED", "0")}"
rescue Interrupt
  puts
end

namespace :server do
  desc "Build the multiplayer server"
  task :build do
    build_server_tool SERVER_PACKAGE, SERVER_BINARY
  end

  desc "Send bots to a server, one process for each (JOIN, COUNT, SECONDS, STAY: seconds until a bot leaves and joins again, TALK: seconds until a bot says something again)"
  task bots: "server:bot" do
    failed, = run_bots(ENV.fetch("JOIN", "localhost:#{SERVER_PORT}"), Integer(ENV.fetch("COUNT", "32")), Integer(ENV.fetch("SECONDS", "60")))
    abort "#{failed} bots failed. See #{LOAD_DIR}" if failed.positive?
  end

  task :bot do
    build_server_tool BOT_PACKAGE, BOT_BINARY
  end

  desc "Measure the rules, the messages and the frame with a full camp, without a network"
  task speed: :generated do
    sh build_tool("crowd")
  end

  desc "Start a server, fill it with bots and measure it (COUNT, SECONDS, STAY, TALK)"
  task load: ["server:build", "server:bot"] do
    port = free_port
    log = "#{BUILD_DIR}/load_server.log"
    server = Process.spawn(SERVER_BINARY, "-port:#{port}", "-seed:3", %i[out err] => log)
    sleep 0.5
    failed, gap, idle = run_bots("localhost:#{port}", Integer(ENV.fetch("COUNT", "256")), Integer(ENV.fetch("SECONDS", "40")))
    puts File.readlines(log).grep(/ tick /).map { |line| line[/\d+ players.*/] }
    faults = []
    faults << "#{failed} bots failed" if failed.positive?
    faults << "#{idle} bots did not walk" if idle.positive?
    faults << "A bot waited #{gap.round} ms for a snapshot. The limit is #{LOAD_LONGEST_GAP_MS} ms" if gap > LOAD_LONGEST_GAP_MS
    abort faults.join("\n") if faults.any?
  ensure
    Process.kill("TERM", server) if server
  end

  desc "Build the multiplayer server for Linux, as one file without dependencies (ARCH=arm64 or amd64, default both); needs Docker"
  task :linux do
    architectures = ENV["ARCH"] ? [ENV["ARCH"]] : SERVER_LINUX_FOLDERS.keys
    architectures.each { |architecture| build_linux_server architecture }
  end

  desc "Build the container image of the server for Fly.io, without a deploy; needs Docker"
  task :image do
    write_fly_files
    sh "docker", "build", "--quiet", "--platform", "linux/amd64", "--tag", container_image(:fly), FLY_DIR
  end

  desc "Deploy the server to the Fly.io app APP (REGION, SIZE); this costs money, and disconnects all players"
  task :deploy do
    app = ENV["APP"] or abort "Set APP to the name of your Fly.io app. `fly apps create <name>` makes one"
    region = ENV["REGION"] ? ["--primary-region", ENV["REGION"]] : []
    write_fly_files
    sh({ "DOCKER_HOST" => docker_address }, "fly", "deploy", "--app", app, *region, "--ha=false", "--local-only", chdir: FLY_DIR)
    puts "Join with #{app}.fly.dev"
  end

  desc "Start a server and the page, and open both to the internet with a Cloudflare quick tunnel until Ctrl-C (SEED); needs cloudflared"
  task tunnel: ["server:build", "web:build"] do
    $stdout.sync = true
    abort "cloudflared is missing. Install it with `brew install cloudflared`" unless system("cloudflared", "--version", out: File::NULL)
    port = free_port
    pages = TCPServer.new("127.0.0.1", 0)
    Thread.new { loop { Thread.new(pages.accept) { |client| web_answer(client, port) } } }
    server = Process.spawn(SERVER_BINARY, "-port:#{port}", "-seed:#{ENV.fetch("SEED", "0")}")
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
    [server, tunnel].compact.each { |process| Process.kill("TERM", process) rescue nil }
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
    server = Process.spawn(SERVER_BINARY, "-port:#{port}", "-seed:3", %i[out err] => log)
    sleep 0.5
    window = Process.spawn(host_binary(:release), "-join:localhost:#{port}", "-name:Cy", "-person:Lamplighter", "-mute",
                           "-data:#{TOGETHER_DIR}/data", "-frames:#{TOGETHER_FRAMES}", %i[out err] => "#{TOGETHER_DIR}/window.log")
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
    Process.kill("TERM", server) if server
  end
end

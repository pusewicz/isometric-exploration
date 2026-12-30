# frozen_string_literal: true

require "digest"
require "json"
require "socket"
require "zlib"

WEB_DIR = "#{BUILD_DIR}/web".freeze
ODIN_DIR = "#{TOOLS_DIR}/odin".freeze
ODIN_MACOS_CHECKSUM = "01f5c5149b86472ada5637d78bd8f21d65ff33c50039516bcc6358f321c138a1"
WEB_PROGRAM = "#{BUILD_DIR}/web_program/game.wasm".freeze
WEB_PAGE_FILES = FileList["web/*"]
WEB_STACK = 4 * 1024 * 1024
WEB_LINK_FLAGS = "--export-table -z stack-size=#{WEB_STACK}".freeze
WEB_PORT = Integer(ENV.fetch("PORT", "8010"))
WEB_CHECK_DIR = "#{BUILD_DIR}/web_check".freeze
WEB_CHECK_TIME = 1
WEB_CHECK_LIMIT = 0.01
WEB_CHECK_WORKERS = 6
WEB_TYPES = {
  ".html" => "text/html; charset=utf-8", ".js" => "text/javascript", ".css" => "text/css", ".json" => "application/json", ".webmanifest" => "application/manifest+json",
  ".wasm" => "application/wasm", ".png" => "image/png", ".flac" => "audio/flac", ".wav" => "audio/wav"
}.freeze

def web_store(name, extension, bytes)
  path = "#{name}-#{Digest::SHA256.hexdigest(bytes)[0, 12]}#{extension}"
  mkdir_p File.dirname("#{WEB_DIR}/#{path}"), verbose: false
  File.binwrite("#{WEB_DIR}/#{path}", bytes)
  path
end

def web_pack(path)
  output = StringIO.new("".b)
  writer = Zlib::GzipWriter.new(output, Zlib::BEST_COMPRESSION)
  writer.mtime = 1
  writer.write(File.binread(path))
  writer.close
  output.string
end

def web_scenes
  FileList["assets/scenes/*/models.pack"].to_h do |models|
    folder = File.dirname(models)
    name = File.basename(folder)
    [name, { models: web_store("scenes/#{name}", ".pack.gz", web_pack(models)),
             textures: web_store("scenes/#{name}", ".png", File.binread("#{folder}/textures.png")) }]
  end
end

def web_sounds
  FileList["assets/sounds/*"].to_h do |path|
    name = File.basename(path, ".*")
    [name, web_store("sounds/#{name}", File.extname(path), File.binread(path))]
  end
end

def web_copy(from, to)
  loop { to.write(from.readpartial(16 * 1024)) }
rescue IOError, SystemCallError
  [from, to].each { |socket| socket.shutdown rescue nil }
end

def web_relay(client, head, port)
  server = TCPSocket.new("127.0.0.1", port)
  [client, server].each { |socket| socket.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1) }
  server.write head
  back = Thread.new { web_copy(server, client) }
  web_copy(client, server)
  back.join
rescue Errno::ECONNREFUSED
  puts "No game server answers on port #{port}. Start one with `rake server`"
  client.write "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
ensure
  server&.close
end

def web_answer(client, server_port = SERVER_DEFAULT_PORT)
  request = client.gets
  head = request.to_s.dup
  while (line = client.gets) && line != "\r\n"
    head << line
  end
  return unless request
  return web_relay(client, "#{head}\r\n", server_port) if head.match?(/^Upgrade: *websocket\r$/i)

  path = request.split[1].to_s.split("?").first.to_s
  path = "/index.html" if path == "/"
  file = File.expand_path("#{WEB_DIR}#{path}")
  found = file.start_with?("#{File.expand_path(WEB_DIR)}/") && File.file?(file)
  body = found ? File.binread(file) : "missing"
  client.write "HTTP/1.1 #{found ? "200 OK" : "404 Not Found"}\r\nContent-Type: #{WEB_TYPES.fetch(File.extname(file), "application/octet-stream")}\r\n" \
               "Content-Length: #{body.bytesize}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
  client.write body
rescue Errno::EPIPE, Errno::ECONNRESET
  nil
ensure
  client.close
end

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

namespace :web do
  desc "Install the pinned Odin in #{ODIN_DIR}, for a computer without Odin"
  task :odin do
    install_archive(*pinned_odin, ODIN_DIR, "--strip-components=1")
  end

  task program: %i[game_info shaders] do
    mkdir_p File.dirname(WEB_PROGRAM), verbose: false
    copy_wgpu_bindings "#{wgpu_directory("web")}/wgpu"
    sh "odin", "build", HOST_PACKAGE, "-target:js_wasm32", "-out:#{WEB_PROGRAM}", *CONFIG_FLAGS.fetch(:release),
       *ENGINE_FLAGS, *wgpu_flags("web"), *MATH_FLAGS, *VET_FLAGS, "-extra-linker-flags:#{WEB_LINK_FLAGS}"
  end

  desc "Build the browser version in #{WEB_DIR}"
  task build: :program do
    rm_rf WEB_DIR, verbose: false
    mkdir_p WEB_DIR, verbose: false
    root = odin_root
    cp ["#{root}/core/sys/wasm/js/odin.js", "#{root}/vendor/wgpu/wgpu.js", "assets/icon.png", *WEB_PAGE_FILES], WEB_DIR, verbose: false
    files = { program: web_store("game", ".wasm", File.binread(WEB_PROGRAM)), scenes: web_scenes, sounds: web_sounds }
    File.write("#{WEB_DIR}/files.json", JSON.generate(files))
    puts format("%s: %.1f MB, the program has %.1f MB", WEB_DIR, FileList["#{WEB_DIR}/**/*"].sum { |path| File.file?(path) ? File.size(path) : 0 } / 1e6,
                File.size(WEB_PROGRAM) / 1e6)
  end

  desc "Build the browser version and publish it under the name of the branch; needs the screenshot-upload command of the owner"
  task publish: :build do
    branch = IO.popen(%w[git branch --show-current], &:read).strip.downcase.gsub(/[^a-z0-9._-]+/, "-").sub(/\A[^a-z0-9]+/, "")
    abort "There is no branch" if branch.empty?
    check_private_paths WEB_DIR
    sh "screenshot-upload", "--as", "dry-fathom/#{branch}", WEB_DIR
  end

  desc "Draw the camp in Chrome and natively, and compare the pictures (PLAYWRIGHT)"
  task check: ["web:build", "build:release"] do
    library = ENV["PLAYWRIGHT"] || Dir[File.expand_path("~/.npm/_npx/*/node_modules/playwright/index.mjs")].max
    abort "Playwright is missing. Set PLAYWRIGHT to its index.mjs" unless library
    rm_rf WEB_CHECK_DIR, verbose: false
    jobs = look_values("Mood").product((1..3).to_a).to_h { |mood, place| ["#{mood}_#{place}", pinned_seed(mood:, place:)] }
    (look_values("Weather") - ["clear"]).each { |weather| jobs[weather] = pinned_seed(weather:) }
    look_values("Resolution").each { |resolution| jobs[resolution] = pinned_seed(resolution:) }
    jobs.transform_values! { |seed| [seed, WEB_CHECK_TIME] }
    jobs["lightning"] = [pinned_seed(mood: "night", weather: "storm"), PINNED_FLASH]
    server = TCPServer.new("127.0.0.1", 0)
    Thread.new { loop { Thread.new(server.accept) { |client| web_answer(client) } } }
    output, status = Open3.capture2e("node", "tools/web/check.mjs", library, "http://localhost:#{server.addr[1]}", WEB_CHECK_DIR,
                                     *jobs.map { |name, (seed, from)| "#{name}=>seed=#{seed}&from=#{from}" })
    hashes = output.scan(/^(\w+): tick \d+, hash (\h+), errors 0$/).to_h
    faults = status.success? ? [] : [output.lines.grep(/^  |rror/).first(5).join]
    queue = Queue.new(jobs.to_a)
    differences = {}
    Array.new(WEB_CHECK_WORKERS) do
      Thread.new do
        while (name, (seed, from) = queue.pop(timeout: 0))
          directory = "#{WEB_CHECK_DIR}/native/#{name}"
          text, = Open3.capture2e(host_binary(:release), "-record:#{directory}", "-seed:#{seed}", "-from:#{from}")
          faults << "#{name}: the state differs" unless hashes[name] && hashes[name] == text[/hash (\h+)/, 1]
          compared, = Open3.capture2e("magick", "compare", "-metric", "MAE", "#{directory}/picture.png", "#{WEB_CHECK_DIR}/#{name}.png", "null:")
          differences[name] = compared[/\(([\d.e-]+)\)/, 1]&.to_f || 1.0
        end
      end
    end.each(&:join)
    differences.sort_by { |_, value| -value }.first(12).each { |name, value| puts format("%-24s %.3f %%", name, value * 100) }
    differences.each { |name, value| faults << format("%s: the picture differs by %.2f %%", name, value * 100) if value > WEB_CHECK_LIMIT }
    abort faults.first(20).join("\n") if faults.any?
    puts format("%d browser pictures differ from the native ones by at most %.2f %%", differences.size, differences.values.max * 100)
  end

  desc "Serve the browser version on http://localhost:#{WEB_PORT} (PORT)"
  task :serve do
    abort "Run `rake web:build` first" unless File.exist?("#{WEB_DIR}/index.html")

    server = TCPServer.new("127.0.0.1", WEB_PORT)
    puts "http://localhost:#{WEB_PORT}"
    loop { Thread.new(server.accept) { |client| web_answer(client) } }
  rescue Interrupt
    puts
  end
end

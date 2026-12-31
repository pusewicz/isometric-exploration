# frozen_string_literal: true

BLOOD_WEB_DIR = "#{BUILD_DIR}/blood_web".freeze
BLOOD_WEB_PROGRAM = "#{BUILD_DIR}/web_program/blood.wasm".freeze
BLOOD_WEB_SCRIPTS = %w[program card input page].freeze
BLOOD_WEB_STACK = 4 * 1024 * 1024

def blood_web_program
  install_box3d "web"
  mkdir_p ["src/browser/vendor/lib", File.dirname(BLOOD_WEB_PROGRAM)], verbose: false
  cp "#{box3d_directory("web")}/box3d/#{BOX3D_LIBRARIES.fetch("web")}", "src/browser/vendor/lib/libbox3d.a", verbose: false
  ENV["BLOOD_CC"] ||= web_compiler
  blood "build", "src/browser", "--target", "wasm32-unknown-unknown", "--emit", "cdylib", "--wasm-stack-size", BLOOD_WEB_STACK.to_s, "-o", BLOOD_WEB_PROGRAM
end

def blood_web_page
  page = File.read("web/index.html")
  scripts = BLOOD_WEB_SCRIPTS.map { |name| "<script src=\"#{name}.js\"></script>" }
  page.sub!(%r{<script src="odin.js"></script>\s*<script src="wgpu.js"></script>\s*}, "") || abort("web/index.html has other scripts")
  page.sub!('<script src="page.js"></script>', scripts.join("\n    ")) || abort("web/index.html has no page.js")
  page
end

namespace :blood do
  desc "Build the browser version of the Blood game in #{BLOOD_WEB_DIR}"
  task "web:build": %i[libraries shaders atlas blood_game_info] do
    blood_web_program
    rm_rf BLOOD_WEB_DIR, verbose: false
    mkdir_p BLOOD_WEB_DIR, verbose: false
    cp ["assets/icon.png", BOX3D_LICENSE, *(WEB_PAGE_FILES - %w[web/index.html web/page.js]), *BLOOD_WEB_SCRIPTS.map { |name| "web/blood/#{name}.js" }], BLOOD_WEB_DIR, verbose: false
    File.write("#{BLOOD_WEB_DIR}/index.html", blood_web_page)
    assets = [*Dir["#{SHADER_DIR}/*"].map { |path| ["shaders/#{File.basename(path)}", path] }, ["atlas.png", "#{ATLAS_DIR}/atlas.png"], ["fire.png", "assets/fire.png"]]
    files = {
      program: web_store("game", ".wasm", File.binread(BLOOD_WEB_PROGRAM), BLOOD_WEB_DIR), scenes: web_scenes(BLOOD_WEB_DIR), sounds: web_sounds(BLOOD_WEB_DIR),
      assets: assets.to_h { |name, path| [name, web_store("assets/#{File.basename(path, ".*")}", File.extname(path), File.binread(path), BLOOD_WEB_DIR)] }
    }
    File.write("#{BLOOD_WEB_DIR}/files.json", JSON.generate(files))
  end

  desc "Serve the browser version of the Blood game on http://localhost:#{WEB_PORT} (PORT)"
  task "web:serve" do
    server = TCPServer.new("127.0.0.1", WEB_PORT)
    puts "http://localhost:#{WEB_PORT}"
    loop { Thread.new(server.accept) { |client| web_answer(client, SERVER_DEFAULT_PORT, BLOOD_WEB_DIR) } }
  rescue Interrupt
    puts
  end
end

# frozen_string_literal: true

ASSETS_DIR = "#{BUILD_DIR}/assets".freeze
MODULE_LIBRARY = "#{HOST_BUILD_DIR}/debug/module.library".freeze
MODULE_INPUTS = %w[src/module src/exchange src/game src/view src/shared src/protocol assets].freeze
SYSTEM_LIBRARY_PATHS = %w[/usr/lib/ /System/].freeze
WATCH_INTERVAL_SECONDS = 0.25

def in_parallel(items, limit: items.size)
  results = Array.new(items.size)
  waiting = Queue.new(items.each_index.to_a).close
  threads = Array.new([limit, items.size].min) do
    Thread.new do
      while (index = waiting.pop)
        results[index] = begin
          [yield(items[index]), nil]
        rescue SystemExit, StandardError => error
          [nil, error]
        end
      end
    end
  end
  threads.each(&:join)
  failure = results.filter_map(&:last).first
  raise failure if failure

  results.map(&:first)
end

def host_binary(config)
  "#{HOST_BUILD_DIR}/#{config}/#{GAME.fetch(:id)}#{EXECUTABLE}"
end

def game_options(**values)
  values.compact.flat_map do |name, value|
    option = "--#{name}"
    case value
    when true then [option]
    when false then []
    else [option, value.to_s]
    end
  end
end

def game_size
  %w[WIDTH HEIGHT].to_h { |name| [name.downcase.to_sym, ENV[name]] }
end

def check_linked_libraries(binary)
  output, status = Open3.capture2("otool", "-L", binary)
  abort "otool failed for #{binary}" unless status.success?
  libraries = output.scan(/^\t(.+) \(compatibility/).flatten
  abort "otool shows no libraries of #{binary}" if libraries.empty?
  outside = libraries.reject { |path| path.start_with?(*SYSTEM_LIBRARY_PATHS) }
  abort "#{binary} uses libraries that other computers do not have:\n  #{outside.join("\n  ")}" if outside.any?
end

def symbols_binary(binary)
  "#{File.dirname(binary)}/symbols/#{File.basename(binary)}"
end

def build_shipped(entry, binary, *flags, **options)
  return build_program(entry, binary, *flags, **options) if HOST_OS == :windows

  symbols = build_program(entry, symbols_binary(binary), "--symbols", *flags, **options)
  sh "strip", *("-S" if HOST_OS == :macos), "-o", binary, symbols, verbose: false
  binary
end

def link_assets(directory)
  target = "#{directory}/assets"
  return update_folder(ASSETS_DIR, target) if HOST_OS == :windows

  ln_sf File.expand_path(ASSETS_DIR), target, verbose: false unless File.exist?(target)
end

def build_game
  binary = build_shipped("desktop.main", host_binary(:release))
  link_assets File.dirname(binary)
  check_linked_libraries binary if HOST_OS == :macos
  if HOST_OS == :windows
    update_file windows_runtime, "#{File.dirname(binary)}/#{WINDOWS_RUNTIME}"
    check_windows_binary binary
  end
  binary
end

def build_module
  pack_atlas
  make_materials
  staged = "#{HOST_BUILD_DIR}/debug/module.staged"
  build_program "module.module_call", staged, "--dev", "--emit", "dylib", "--state-type", "exchange.Exchange"
  mv staged, MODULE_LIBRARY, verbose: false
end

def build_workbench
  return build_program("desktop.main", host_binary(:debug), "--dev") && link_assets(File.dirname(host_binary(:debug))) if HOST_OS == :windows

  rm_f FileList["#{MODULE_LIBRARY}.*"], verbose: false
  build_module
  build_program "workbench.main", host_binary(:debug), "--dev", "--export-rt"
  link_assets File.dirname(host_binary(:debug))
end

def module_stamp
  FileList[*MODULE_INPUTS.map { |directory| "#{directory}/**/*" }].to_h { |path| [path, File.mtime(path)] }
rescue Errno::ENOENT
  {}
end

def run_with_hot_reload(*command)
  stamp = module_stamp
  pid = Process.spawn(*command)
  until Process.wait(pid, Process::WNOHANG)
    sleep WATCH_INTERVAL_SECONDS
    current = module_stamp
    next if current == stamp

    stamp = current
    begin
      build_module
    rescue RuntimeError => error
      warn error.message
    end
  end
  abort "The game failed: #{$?}" unless $?.success?
rescue Interrupt
  Process.wait(pid)
end

def game_commit
  ENV.fetch("GAME_COMMIT") do
    commit, _, status = Open3.capture3("git", "describe", "--always", "--dirty", "--abbrev=10", "--exclude=*")
    status.success? ? commit.strip : "none"
  end
end

task :game_info do
  constants = GAME.merge(commit: game_commit).map { |key, value| "pub const #{key.upcase}: str = #{value.dump}" }
  mkdir_p GAME_INFO_DIR, verbose: false
  { "package.blood" => "Package { name: \"game_info\" }\n", "game_info.blood" => "namespace game_info\n\n#{constants.join("\n")}\n" }.each do |name, text|
    path = "#{GAME_INFO_DIR}/#{name}"
    File.write(path, text) unless File.exist?(path) && File.read(path) == text
  end
end

def asset_files
  shaders = HOST_OS == :macos ? "#{SHADER_DIR}/*.{wgsl,metal}" : "#{SHADER_DIR}/*.wgsl"
  files = FileList[shaders].to_h { |path| ["shaders/#{File.basename(path)}", path] }
  ["#{ATLAS_DIR}/atlas.png", "assets/fire.png", "assets/icon.png"].each { |path| files[File.basename(path)] = path }
  FileList["assets/{scenes,sounds}/**/*"].each { |path| files[path.delete_prefix("assets/")] = path if File.file?(path) }
  files
end

task assets_folder: %i[shaders atlas] do
  files = asset_files
  old = Dir["#{ASSETS_DIR}/**/*"].select { |path| File.symlink?(path) || (File.file?(path) && !files.key?(path.delete_prefix("#{ASSETS_DIR}/"))) }
  rm_f old, verbose: false
  files.each { |name, path| update_file path, "#{ASSETS_DIR}/#{name}" }
end

task sources: %i[game_info atlas materials:generate]
task generated: %i[libraries sources assets_folder]

desc "Build the debug binary and the hot-reload library"
task build: "build:debug"

namespace :build do
  desc "Build only the hot-reload library; a running debug binary loads it"
  task module: :game_info do
    build_module
  end

  task debug: :generated do
    build_workbench
  end

  desc "Build the release binary"
  task release: :generated do
    build_game
  end
end

desc "Run the debug binary, and except on Windows reload the game and the view when they change (ARGS)"
task run: "build:debug" do
  command = [host_binary(:debug), *ENV.fetch("ARGS", "").split]
  HOST_OS == :windows ? sh(*command) : run_with_hot_reload(*command)
end

namespace :run do
  desc "Build and run the release binary (ARGS)"
  task release: "build:release" do
    sh host_binary(:release), *ENV.fetch("ARGS", "").split
  end
end

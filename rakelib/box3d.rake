# frozen_string_literal: true

require "etc"

BOX3D_LIBRARIES = {
  "macos-aarch64" => "lib/darwin/libbox3d.a",
  "linux-x86_64" => "lib/linux-amd64/libbox3d.a",
  "linux-aarch64" => "lib/linux-arm64/libbox3d.a",
  "windows-x86_64-msvc" => "lib/box3d.lib",
  "web" => "lib/box3d_wasm.o"
}.freeze
BOX3D_LICENSE = "packaging/box3d-license.txt"
BOX3D_SMALLEST_LIBRARY = 100_000
BOX3D_FLAGS = %w[-w -O2 -std=gnu17 -ffp-contract=off -Iinclude].freeze

def box3d_directory(platform)
  "#{TOOLS_DIR}/box3d-#{platform}"
end

def copy_box3d_bindings(directory)
  mkdir_p directory, verbose: false
  cp FileList["#{odin_root}/vendor/box3d/*.odin"], directory, verbose: false
end

def box3d_bindings_current?(platform)
  Dir["#{odin_root}/vendor/box3d/*.odin"].all? do |path|
    copy = "#{box3d_directory(platform)}/box3d/#{File.basename(path)}"
    File.exist?(copy) && FileUtils.identical?(path, copy)
  end
end

def web_compiler
  choices = [ENV["WASM_CC"], "clang", *Dir["/opt/homebrew/opt/llvm*/bin/clang"]].compact
  choices.find { |clang| Open3.capture2e(clang, "--print-targets").first.include?("wasm32") rescue false } ||
    abort("No clang can compile for wasm32. Install one with `brew install llvm`, or set WASM_CC")
end

def box3d_compiler(platform)
  case platform_system(platform)
  when :macos then ["clang", "-arch", "arm64", "-mmacosx-version-min=#{MACOS_MINIMUM_VERSION}"]
  when :linux then %w[cc -fPIC]
  else abort "The Box3D of this Odin has no library for #{platform}"
  end
end

def compile_box3d(platform, library)
  source = "#{odin_root}/vendor/box3d/src"
  work = File.expand_path("#{BUILD_DIR}/work/box3d-#{platform}")
  rm_rf work, verbose: false
  mkdir_p work, verbose: false
  sources = Dir["#{source}/src/*.c"]
  if platform == "web"
    compiler = [web_compiler, "--target=wasm32", "--sysroot=#{odin_root}/vendor/libc-shim", "-include", "wasm_compat.h", "-DBOX3D_DISABLE_SIMD", "-DNDEBUG"]
    sources << "#{source}/wasm_compat.c"
  else
    compiler = box3d_compiler(platform)
  end
  objects = sources.each_slice(Etc.nprocessors).flat_map do |paths|
    runs = paths.map do |path|
      object = "#{work}/#{File.basename(path, ".c")}.o"
      [object, Process.spawn(*compiler, *BOX3D_FLAGS, "-c", path, "-o", object, chdir: source)]
    end
    runs.map { |object, pid| Process.wait2(pid).last.success? ? object : abort("Box3D does not compile for #{platform}") }
  end
  platform == "web" ? sh("wasm-ld", "-r", "-o", library, *objects, verbose: false) : sh("ar", "rcs", library, *objects, verbose: false)
end

def box3d_windows_library
  "#{box3d_directory(WINDOWS_PLATFORM)}/box3d/lib/box3d.lib"
end

def box3d_windows_build_commands
  directory = "#{box3d_directory(WINDOWS_PLATFORM)}/box3d"
  copy_box3d_bindings directory
  rm_rf "#{directory}/src", verbose: false
  cp_r "#{odin_root}/vendor/box3d/src", directory, verbose: false
  mkdir_p "#{directory}/lib", verbose: false
  compile = "cd #{directory}/src && x86_64-w64-mingw32-gcc #{BOX3D_FLAGS.join(" ")} -c src/*.c && x86_64-w64-mingw32-ar rcs ../lib/box3d.lib *.o && rm *.o"
  [["sh", "-c", compile]]
end

def install_box3d(platform)
  name = BOX3D_LIBRARIES.fetch(platform) { return }
  library = File.expand_path("#{box3d_directory(platform)}/box3d/#{name}")
  return if File.exist?(library) && box3d_bindings_current?(platform)

  rm_rf box3d_directory(platform), verbose: false
  copy_box3d_bindings "#{box3d_directory(platform)}/box3d"
  mkdir_p File.dirname(library), verbose: false
  shipped = "#{odin_root}/vendor/box3d/#{name}"
  if File.exist?(shipped) && File.size(shipped) > BOX3D_SMALLEST_LIBRARY
    cp shipped, library, verbose: false
  else
    compile_box3d platform, library
  end
end

def box3d_flags(platform)
  install_box3d platform
  ["-collection:box3d=#{box3d_directory(platform)}"]
end

namespace :box3d do
  desc "Install Box3D for this computer; without a library in Odin it compiles the source"
  task :install do
    install_box3d HOST_PLATFORM
  end
end

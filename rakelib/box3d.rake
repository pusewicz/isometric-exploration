# frozen_string_literal: true

require "etc"

BOX3D_COMMIT = "3fc20f5b453ba9e14cdf54ecafa87a2a4bcdf53c"
BOX3D_CHECKSUM = "3ce36c2c5c39d24a811e880910327c9a3cc31e4c6278d8d2e5da2b0a48f94df6"
BOX3D_SOURCE_DIR = "#{TOOLS_DIR}/box3d-#{BOX3D_COMMIT[0, 10]}-source".freeze
BOX3D_LICENSE = "packaging/box3d-license.txt"
BOX3D_FLAGS = %w[-w -O2 -std=gnu17 -ffp-contract=off].freeze
BOX3D_WEB_HEADERS = "src/browser/include"

def box3d_library(platform)
  "#{TOOLS_DIR}/box3d-#{BOX3D_COMMIT[0, 10]}-#{platform}/#{platform == WINDOWS_PLATFORM ? "box3d_release.lib" : "libbox3d.a"}"
end

def box3d_source
  install_archive "https://github.com/erincatto/box3d/archive/#{BOX3D_COMMIT}.tar.gz", BOX3D_CHECKSUM, BOX3D_SOURCE_DIR, "--strip-components=1"
  BOX3D_SOURCE_DIR
end

def web_compiler
  choices = [ENV["WASM_CC"], "clang", *Dir["/opt/homebrew/opt/llvm*/bin/clang"]].compact
  choices.find { |clang| Open3.capture2e(clang, "--print-targets").first.include?("wasm32") rescue false } ||
    abort("No clang can compile for wasm32. Install one with `brew install llvm`, or set WASM_CC")
end

def web_archiver
  folder = File.dirname(web_compiler)
  choices = [("#{folder}/llvm-ar" if folder != "."), "llvm-ar", *Dir["/usr/lib/llvm-*/bin/llvm-ar"]].compact
  choices.find { |archiver| Open3.capture2e(archiver, "--version").last.success? rescue false } || abort("There is no llvm-ar next to clang")
end

def box3d_commands(platform, sources, work, library)
  includes = ["-I#{BOX3D_SOURCE_DIR}/include"]
  if platform == WINDOWS_PLATFORM
    compile = ["cl.exe", "/nologo", "/O2", "/MT", "/std:c17", "/fp:precise", "/DNDEBUG", "/w", "/I", "#{BOX3D_SOURCE_DIR}/include"]
    return [->(source, object) { [*compile, "/c", source, "/Fo#{object}"] }, ["lib.exe", "/nologo", "/out:#{library}"]]
  end
  compiler, archiver = case platform_system(platform)
                       when :web then [[web_compiler, "--target=wasm32", "-isystem", BOX3D_WEB_HEADERS, "-DBOX3D_DISABLE_SIMD", "-DNDEBUG"], web_archiver]
                       when :macos then [["clang", "-arch", "arm64", "-mmacosx-version-min=#{MACOS_MINIMUM_VERSION}"], "ar"]
                       else [%w[cc -fPIC], "ar"]
                       end
  [->(source, object) { [*compiler, *BOX3D_FLAGS, *includes, "-c", source, "-o", object] }, [archiver, "rcs", library]]
end

def install_box3d(platform)
  library = box3d_library(platform)
  return library if File.exist?(library)

  load_visual_studio
  sources = FileList["#{box3d_source}/src/*.c"]
  work = "#{BUILD_DIR}/work/box3d-#{platform}"
  rm_rf work, verbose: false
  mkdir_p [work, File.dirname(library)], verbose: false
  compile, archive = box3d_commands(platform, sources, work, library)
  puts "Compiling Box3D for #{platform}"
  objects = sources.map { |source| "#{work}/#{File.basename(source, ".c")}.o" }
  sources.zip(objects).each_slice(Etc.nprocessors) do |pairs|
    runs = pairs.map { |source, object| Process.spawn(*compile.call(source, object)) }
    abort "Box3D does not compile for #{platform}" unless runs.map { |pid| Process.wait2(pid).last.success? }.all?
  end
  sh(*archive, *objects, verbose: false)
  library
end

namespace :box3d do
  desc "Build the pinned static Box3D"
  task :install do
    install_box3d HOST_PLATFORM
  end
end

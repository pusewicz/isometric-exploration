# frozen_string_literal: true

WINDOWS_PLATFORM = "windows-x86_64-msvc"
BLOOD_VERSION = File.read("workspace.blood")[/toolchain: "([^"]+)"/, 1] || abort("workspace.blood has no toolchain")
BLOOD_DIR = "#{TOOLS_DIR}/blood-#{BLOOD_VERSION}-#{HOST_PLATFORM}".freeze
BLOOD_RELEASES = {
  "linux-x86_64" => ["linux-x86_64.tar.gz", "6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b"],
  "linux-aarch64" => ["linux-arm64.tar.gz", "657610f36a2c0b04148a651f2f1308f58ef304e11f2991a4b7e0ad2207db1bce"],
  "macos-aarch64" => ["macos-arm64.tar.gz", "67037f4b13d6e8eacfd9f320dac2a02f9f6fe393263bed06d02ba281db2d9ee1"],
  WINDOWS_PLATFORM => ["windows-x86_64.zip", "096ab95093b94792736121437f43f5eed7a240d14030196c126db79dd1f6aa0b"]
}.freeze
BLOOD_PROGRAM = HOST_OS == :windows ? "#{BLOOD_DIR}/bin/blood.exe" : "#{BLOOD_DIR}/blood"
BLOOD_PACKAGES = FileList["{src,src/engine,tools}/*/package.blood"].map { |path| File.dirname(path) }
MACOS_MINIMUM_VERSION = "27.0"

def blood_constant(path, name)
  File.read(path)[/^(?:pub )?const #{name}: [\w<>.]+ = "?([^"\n]+?)"?$/, 1] || abort("#{path} has no #{name}")
end

def blood_number(path, name)
  Integer(blood_constant(path, name).delete("_"))
end

def blood_values(path, type)
  body = File.read(path)[/^pub enum #{type} \{(.*?)\}/m, 1] || abort("#{path} has no #{type}")
  body.scan(/\b[A-Z]\w*/).map { |name| name.gsub(/(?<=[a-z0-9])(?=[A-Z])|(?<=[a-z])(?=\d)/, "_").downcase }
end

def blood(*arguments, environment: {}, **options)
  abort "There is no Blood. Run `rake blood:install`" unless File.exist?(BLOOD_PROGRAM)
  load_visual_studio
  Rake::Task[:sources].invoke
  environment = { "MACOSX_DEPLOYMENT_TARGET" => MACOS_MINIMUM_VERSION, **environment } if HOST_OS == :macos
  sh environment, File.expand_path(BLOOD_PROGRAM), *arguments, **options
end

def build_program(entry, output, *flags, **options)
  mkdir_p File.dirname(output), verbose: false
  blood "build", entry, *flags, "-o", output, **options
  output
end

def build_tool(name)
  build_program "#{name}.main", "#{HOST_BUILD_DIR}/tools/#{name}#{EXECUTABLE}"
end

def update_file(source, target)
  return if File.exist?(target) && FileUtils.identical?(source, target)

  mkdir_p File.dirname(target), verbose: false
  cp source, target, verbose: false
end

def update_folder(source, target)
  FileList["#{source}/**/*"].each { |path| update_file(path, "#{target}#{path.delete_prefix(source)}") if File.file?(path) }
end

def library_name(name)
  HOST_OS == :windows ? "#{name}.lib" : "lib#{name}.a"
end

namespace :blood do
  desc "Install the pinned Blood #{BLOOD_VERSION} in #{BLOOD_DIR}"
  task :install do
    name, checksum = BLOOD_RELEASES[HOST_PLATFORM] || abort("There is no pinned Blood for #{HOST_PLATFORM}")
    install_archive "https://github.com/anomalyco/blood/releases/download/v#{BLOOD_VERSION}/blood-#{BLOOD_VERSION}-#{name}", checksum, BLOOD_DIR
  end
end

task :libraries do
  abort "miniaudio is missing or old. Run `rake miniaudio:install`" unless miniaudio_current?(HOST_PLATFORM)
  { "sdl" => ["SDL3", sdl_library(HOST_PLATFORM)], "audio" => ["miniaudio", miniaudio_library(HOST_PLATFORM)],
    "gpu" => ["wgpu_native", wgpu_library(HOST_PLATFORM)], "physics" => ["box3d", box3d_library(HOST_PLATFORM)] }.each do |package, (name, library)|
    abort "#{library} is missing. Run `rake setup`" unless File.exist?(library)
    update_file library, "src/engine/#{package}/vendor/lib/#{library_name(name)}"
  end
  update_folder "#{sdl_directory(HOST_PLATFORM)}/include", "src/engine/sdl/vendor/include"
  update_folder "#{sdl_directory(HOST_PLATFORM)}/include/SDL3", "src/engine/audio/vendor/include/SDL3"
  update_folder "#{wgpu_directory(HOST_PLATFORM)}/include", "src/engine/gpu/vendor/include"
  update_file "#{miniaudio_directory(HOST_PLATFORM)}/miniaudio.h", "src/engine/audio/vendor/include/miniaudio.h"
end

# frozen_string_literal: true

WINDOWS_NATIVE_PLATFORM = "windows-x86_64-msvc"
WINDOWS_ODIN_CHECKSUM = "d5553b2200d810cdaf8b0a5bb9926a9b69d5626e7d857640327395a8045400d3"
WINDOWS_ODINFMT_URL = "https://github.com/DanielGavin/ols/releases/download/dev-2026-12/ols-x86_64-pc-windows-msvc.zip"
WINDOWS_ODINFMT_CHECKSUM = "2a675dffce68ed9c644046b5d7f3c18fd5cf379ae8e695e51ea02fd56dc08909"
WINDOWS_NATIVE_WORK_DIR = "#{BUILD_DIR}/work/windows-native".freeze
WINDOWS_VENDOR_DIR = "#{TOOLS_DIR}/vendor-#{WINDOWS_NATIVE_PLATFORM}".freeze
WINDOWS_VENDOR_PACKAGES = %w[sdl3 vulkan x11/xlib microui box3d].freeze
WINDOWS_TAR = "#{ENV.fetch("SystemRoot", "C:/Windows").tr("\\", "/")}/System32/tar.exe".freeze
VSWHERE = "#{ENV.fetch("ProgramFiles(x86)", "C:/Program Files (x86)").tr("\\", "/")}/Microsoft Visual Studio/Installer/vswhere.exe".freeze
VISUAL_CPP = "Microsoft.VisualStudio.Component.VC.Tools.x86.x64"
WINDOWS_RUNTIME_LIBRARY = /\A(?:vcruntime|msvcp|msvcr|ucrtbase|concrt)/i

def load_visual_studio
  return if HOST_OS != :windows || ENV["VSCMD_ARG_TGT_ARCH"] == "x64"

  hint = "Install the Visual Studio Build Tools with the workload \"Desktop development with C++\""
  abort hint unless File.exist?(VSWHERE)
  folder, status = Open3.capture2(VSWHERE, "-latest", "-products", "*", "-requires", VISUAL_CPP, "-property", "installationPath", "-utf8")
  abort hint if !status.success? || folder.strip.empty?
  ENV["PATH"] = [ENV.fetch("PATH"), File.dirname(VSWHERE)].join(File::PATH_SEPARATOR)
  output, status = Open3.capture2("cmd.exe", "/d", "/c", "chcp 65001>nul&.\\vcvars64.bat>nul&&set",
                                  chdir: "#{folder.strip}/VC/Auxiliary/Build", binmode: true)
  abort "vcvars64.bat failed" unless status.success?
  output.force_encoding("UTF-8").each_line(chomp: true) do |line|
    name, value = line.split("=", 2)
    ENV[name] = value if value && !name.empty?
  end
  abort "vcvars64.bat did not select the compiler for x64" unless ENV["VSCMD_ARG_TGT_ARCH"] == "x64"
end

def copy_windows_vendor(library)
  WINDOWS_VENDOR_PACKAGES.each do |name|
    mkdir_p "#{WINDOWS_VENDOR_DIR}/#{name}", verbose: false
    cp FileList["#{odin_root}/vendor/#{name}/*.odin"], "#{WINDOWS_VENDOR_DIR}/#{name}", verbose: false
  end
  cp library, "#{WINDOWS_VENDOR_DIR}/sdl3/SDL3.lib", verbose: false
  mkdir_p "#{WINDOWS_VENDOR_DIR}/box3d/lib", verbose: false
  cp "#{odin_root}/vendor/box3d/lib/box3d.lib", "#{WINDOWS_VENDOR_DIR}/box3d/lib", verbose: false
end

def build_windows_resource(config)
  load_visual_studio
  work = "#{WINDOWS_NATIVE_WORK_DIR}/#{config}"
  render_template "packaging/windows/game.rc.erb", "#{work}/game.rc"
  sh "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "packaging/windows/icon.ps1",
     File.expand_path("assets/icon.png"), File.expand_path("#{work}/icon.ico"), verbose: false
  sh "rc.exe", "/nologo", "/i", work, "/fo", "#{work}/game.res", "#{work}/game.rc", verbose: false
  "#{work}/game.res"
end

def check_windows_libraries(binary)
  output, status = Open3.capture2("dumpbin.exe", "/nologo", "/dependents", binary)
  abort "dumpbin failed for #{binary}" unless status.success?
  libraries = output.scan(/^\s+(\S+\.dll)\s*$/i).flatten
  abort "dumpbin shows no libraries of #{binary}" if libraries.empty?
  system = File.dirname(WINDOWS_TAR)
  outside = libraries.reject do |name|
    !name.match?(WINDOWS_RUNTIME_LIBRARY) && (name.match?(/\Aapi-ms-win-/i) || File.exist?("#{system}/#{name}"))
  end
  abort "#{binary} uses libraries that other computers do not have:\n  #{outside.join("\n  ")}" if outside.any?
end

def write_zip(archive, directory, *names)
  if HOST_OS == :windows
    sh WINDOWS_TAR, "-a", "-c", "-f", archive, "-C", directory, *names, verbose: false
  else
    cd(directory, verbose: false) { sh "zip", "-q", "-X", "-r", archive, *names, verbose: false }
  end
end

def zip_commands(path)
  return [["unzip", "-Z1", path], ["unzip", "-p", path]] unless HOST_OS == :windows

  [[WINDOWS_TAR, "-t", "-f", path], [WINDOWS_TAR, "-x", "-O", "-f", path]]
end

def windows_odin_url
  pinned_linux_odin.first.sub("odin-linux-", "odin-windows-").sub(/\.tar\.gz\z/, ".zip")
end

def install_pinned_tool(url, checksum, target, *tar_flags)
  stamp = "pinned.txt"
  return if File.exist?("#{target}/#{stamp}") && File.read("#{target}/#{stamp}") == checksum

  fresh = "#{target}-new"
  rm_rf fresh, verbose: false
  install_archive url, checksum, fresh, *tar_flags
  yield fresh if block_given?
  File.write("#{fresh}/#{stamp}", checksum)
  rm_rf target, verbose: false
  mv fresh, target, verbose: false
end

def install_windows_odin
  install_pinned_tool windows_odin_url, WINDOWS_ODIN_CHECKSUM, ODIN_DIR, "--strip-components=1"
  install_pinned_tool(WINDOWS_ODINFMT_URL, WINDOWS_ODINFMT_CHECKSUM, ODINFMT_DIR) do |folder|
    formatter = FileList["#{folder}/odinfmt*.exe"].first or abort "The archive has no odinfmt"
    mv formatter, "#{folder}/odinfmt.exe", verbose: false unless File.basename(formatter) == "odinfmt.exe"
  end
end

# frozen_string_literal: true

WINDOWS_TAR = "#{ENV.fetch("SystemRoot", "C:/Windows").tr("\\", "/")}/System32/tar.exe".freeze
VSWHERE = "#{ENV.fetch("ProgramFiles(x86)", "C:/Program Files (x86)").tr("\\", "/")}/Microsoft Visual Studio/Installer/vswhere.exe".freeze
VISUAL_CPP = "Microsoft.VisualStudio.Component.VC.Tools.x86.x64"
WINDOWS_RUNTIME = "vcruntime140.dll"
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

def windows_runtime
  load_visual_studio
  folder = ENV.fetch("VCToolsRedistDir", "").tr("\\", "/").chomp("/")
  Dir["#{folder}/x64/Microsoft.VC*.CRT/#{WINDOWS_RUNTIME}"].first ||
    abort("#{WINDOWS_RUNTIME} is missing. Add \"C++ Redistributable Update\" to the Visual Studio Build Tools")
end

def check_windows_binary(binary)
  abort "#{binary} has no DPI awareness for each display" unless File.binread(binary).match?(/PerMonitorV2/i)

  output, status = Open3.capture2("dumpbin.exe", "/nologo", "/dependents", binary)
  abort "dumpbin failed for #{binary}" unless status.success?
  libraries = output.scan(/^\s+(\S+\.dll)\s*$/i).flatten
  abort "dumpbin shows no libraries of #{binary}" if libraries.empty?
  system = File.dirname(WINDOWS_TAR)
  outside = libraries.reject do |name|
    next true if name.casecmp?(WINDOWS_RUNTIME) && File.exist?("#{File.dirname(binary)}/#{WINDOWS_RUNTIME}")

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

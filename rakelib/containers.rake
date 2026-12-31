# frozen_string_literal: true

LINUX_PLATFORM = "linux-x86_64"
VIRTUAL_DISPLAY = ["xvfb-run", "-a", "-s", "-screen 0 1600x900x24"].freeze
SMOKE_FAILURE = /\[ERROR|\[FATAL|panic|blood (trap|crash)|validation (error|warning)|VUID-/i

def container_image(system)
  "#{GAME.fetch(:id)}-#{system}"
end

def container_command(system, *command)
  ["docker", "run", "--rm", "--init", "--platform", "linux/amd64", "--volume", "#{Dir.pwd}:/game",
   "--env", "GAME_COMMIT=#{game_commit}", "--env", "SDL_AUDIO_DRIVER=dummy", container_image(system), *command]
end

def run_in_container(system, *command)
  sh(*container_command(system, *command))
end

def capture_in_container(system, *command)
  Open3.capture2e(*container_command(system, *VIRTUAL_DISPLAY, *command))
end

namespace :container do
  task :linux do
    sh "docker", "build", "--quiet", "--platform", "linux/amd64", "--tag", container_image(:linux), "packaging/linux"
    run_in_container :linux, "rake", "container:tools"
  end

  task tools: "blood:install" do
    Rake::Task["slang:install"].invoke
    Rake::Task["sdl:install"].invoke unless File.exist?(sdl_library(HOST_PLATFORM))
    Rake::Task["miniaudio:install"].invoke unless miniaudio_current?(HOST_PLATFORM)
    %w[wgpu:install box3d:install].each { |name| Rake::Task[name].invoke }
  end
end

namespace :build do
  desc "Build the Linux version for the Steam Linux Runtime 4.0; needs Docker"
  task linux: "container:linux" do
    run_in_container :linux, "rake", "build:release"
  end
end

namespace :smoke do
  desc "Test the Linux version, and present FRAMES frames with GPU validation; needs Docker"
  task linux: "container:linux" do
    run_in_container :linux, "rake", "test"
    run_in_container :linux, *VIRTUAL_DISPLAY, "rake", "reference:check"
    run_in_container :linux, "rake", "build:debug"
    binary = "#{BUILD_DIR}/#{LINUX_PLATFORM}/debug/#{GAME.fetch(:id)}"
    output, status = capture_in_container(:linux, binary, "--frames", ENV.fetch("FRAMES", "60"), *SMOKE_FLAGS)
    puts output
    abort "The Linux version failed" if !status.success? || output.match?(SMOKE_FAILURE)
    check_crash_reports(binary) { |*command| capture_in_container(:linux, *command) }
  end
end

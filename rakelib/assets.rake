# frozen_string_literal: true

ASSET_SCRIPT = "assets/draw.rb"

if File.exist?(ASSET_SCRIPT)
  namespace :assets do
    desc "Draw the font and the icon again"
    task :draw do
      ruby ASSET_SCRIPT
    end
  end
end

MODEL_SCRIPTS = FileList["tools/blender/*.py"].exclude("tools/blender/pixel.py")

namespace :assets do
  desc "Make all sounds again"
  task :sounds do
    ruby "tools/sounds.rb"
  end

  desc "Build the models, the textures and the level with Blender"
  task :models do
    scripts = ENV["NAME"] ? ["tools/blender/#{ENV["NAME"]}.py"] : MODEL_SCRIPTS
    scripts.each do |script|
      output, status = Open3.capture2e({ "PYTHONDONTWRITEBYTECODE" => "1" }, "blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", script)
      abort output unless status.success?
      puts output.lines.grep(/^(PACK|TILES|NOTE) /)
    end
    sh "odinfmt", "-w", "src/game/level_data.odin", verbose: false
  end
end

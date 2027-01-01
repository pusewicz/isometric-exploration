# frozen_string_literal: true

ASSET_SCRIPT = "assets/draw.rb"

CONSOLE_SCRIPT = "tools/blender/console/console.py"
FIRE_URL = "https://unity3d.com/files/labs/downloads/vfx/assets01/SmallFlame01-smaller-temperature/SmallFlame01-smaller-flipbooks.zip"
FIRE_CHECKSUM = "baf3715f31bfce41c051fac67f211ac78da862ece0ec7662f9cc70f2f20b9734"
FIRE_SOURCE_DIR = "#{TOOLS_DIR}/unity-small-flame".freeze
CONSOLE_RAW = "#{BUILD_DIR}/look/console.png".freeze
CONSOLE_SHEET = "#{BUILD_DIR}/look/console_sheet.png".freeze

def pack_atlas
  ruby "tools/atlas.rb", verbose: false
end

desc "Pack the pictures of assets/sprites to one atlas, and write the place of each one for Odin"
task :atlas do
  pack_atlas
end

def make_materials(*command)
  ruby "tools/materials.rb", *command, verbose: false
end

desc "Show all materials of assets/scenes/camp/materials.txt"
task :materials do
  make_materials "list"
end

namespace :materials do
  desc "Check the materials and write their table for Odin"
  task :generate do
    make_materials
  end

  desc "Add a material from an existing one; NAME=moss LIKE=stone, and COLOR=, TEXTURE=, SCALE=, KIND=, SHINE=, GLOW= or SMOOTH= for what differs"
  task :add do
    make_materials "add"
  end

  desc "Change a material; NAME=moss and COLOR=, TEXTURE=, SCALE=, KIND=, SHINE=, GLOW= or SMOOTH="
  task :change do
    make_materials "change"
  end
end

if File.exist?(ASSET_SCRIPT)
  namespace :assets do
    desc "Draw the font, the cursors and the arrows again"
    task :draw do
      ruby ASSET_SCRIPT
    end
  end
end

WARDROBE_SOURCE = "tools/wardrobe/people.rb"
WARDROBE_BUILD = "#{BUILD_DIR}/wardrobe".freeze
WARDROBE_SCRIPT = "tools/blender/camp/wardrobe.py"

def run_blender(script, *arguments)
  output, status = Open3.capture2e({ "PYTHONDONTWRITEBYTECODE" => "1" }, "blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", script, "--", *arguments)
  abort output unless status.success?
  puts output.lines.grep(/^(PACK|TILES|NOTE|CLIPS) /)
end

MODEL_SCRIPTS = FileList["tools/blender/*.py"].exclude("tools/blender/pixel.py")

namespace :assets do
  desc "Make the icon from the diving bell of the camp"
  task icon: "build:fast" do
    mkdir_p LOOK_DIR, verbose: false
    bell = look_shot("#{LOOK_DIR}/icon.png", place: 2)
    round = "roundrectangle 0,0 1023,1023 200,200"
    sh "magick", bell, "-crop", "192x192+603+108", "+repage", "-filter", "point", "-resize", "1024x1024",
       "(", "-size", "1024x1024", "xc:none", "-fill", "white", "-draw", round, ")", "-compose", "DstIn", "-composite",
       "-strip", "assets/icon.png", verbose: false
  end

  desc "Make all sounds again, without the music"
  task :sounds do
    ruby "tools/sounds.rb"
    ruby "tools/sounds_camp.rb"
  end

  desc "Make the fire animation again from the CC0 flames of Unity"
  task :fire do
    install_archive FIRE_URL, FIRE_CHECKSUM, FIRE_SOURCE_DIR
    ruby "tools/fire.rb", "#{FIRE_SOURCE_DIR}/SmallFlame01-smaller_16x4.tga"
    sh "odinfmt", "-w", "src/shared/fire_data.odin", verbose: false
  end

  desc "Build the console of the interface with Blender, and cut it into sprites"
  task :console do
    mkdir_p File.dirname(CONSOLE_RAW), verbose: false
    environment = { "PYTHONDONTWRITEBYTECODE" => "1", "CONSOLE_RAW" => File.expand_path(CONSOLE_RAW) }
    output, status = Open3.capture2e(environment, "blender", "-b", "--factory-startup", "--python-exit-code", "1", "-P", CONSOLE_SCRIPT)
    abort output unless status.success?
    sh "magick", CONSOLE_RAW, "-filter", "box", "-resize", "25%", "-unsharp", "0x0.6+0.5+0", CONSOLE_SHEET, verbose: false
    output.scan(/^CUT (\w+) (\S+)$/) do |name, place|
      sh "magick", CONSOLE_SHEET, "-crop", place, "+repage", "-strip", "PNG32:assets/sprites/#{name}.png", verbose: false
    end
    sh "odinfmt", "-w", "src/view/console_data.odin", verbose: false
  end

  desc "Make the music of the camp and of the fight again; needs flac (NAME=music or NAME=battle)"
  task :music do
    names = ENV["NAME"] ? [ENV["NAME"]] : %w[music battle]
    names.each { |name| ruby "--yjit", "tools/#{name}.rb" }
  end

  desc "Put the clothes of tools/wardrobe into the models; SCRAPWRIGHT=<folder of the gem> first builds them again from people.rb"
  task :wardrobe do
    if ENV["SCRAPWRIGHT"]
      mkdir_p WARDROBE_BUILD, verbose: false
      run_blender "#{ENV["SCRAPWRIGHT"]}/adapters/dry_fathom_clips.py", Dir.pwd, "#{WARDROBE_BUILD}/clips.json"
      ruby "#{ENV["SCRAPWRIGHT"]}/exe/scrapwright", WARDROBE_SOURCE, "-o", WARDROBE_BUILD, verbose: false
      cp "#{WARDROBE_BUILD}/people.wardrobe", "tools/wardrobe/people.wardrobe", verbose: false
    end
    run_blender WARDROBE_SCRIPT
    sh "odinfmt", "-w", "src/view/wardrobe_data.odin", verbose: false
  end

  desc "Build the models, the textures and the level with Blender"
  task :models do
    scripts = ENV["NAME"] ? ["tools/blender/#{ENV["NAME"]}.py"] : MODEL_SCRIPTS
    scripts.each { |script| run_blender script }
    sh "odinfmt", "-w", "src/game/level_data.odin", verbose: false
    sh "odinfmt", "-w", "src/view/wardrobe_data.odin", verbose: false
  end
end

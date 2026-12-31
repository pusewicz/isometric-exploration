# frozen_string_literal: true

require "fileutils"

SCENE_DIR = "assets/scenes/camp"
MATERIAL_FILE = "#{SCENE_DIR}/materials.txt"
TEXTURE_FILE = "#{SCENE_DIR}/textures.txt"
MODEL_FILE = "#{SCENE_DIR}/models/index.pack"
OUTPUT_DIR = "build/materials"
COLUMNS = %w[name color texture scale kind shine glow smooth].freeze
KINDS = %w[solid water unlit figure ground cutout flame ember lamp paint metal].freeze
NONE = "-"
NO_LAYER = 255
LIMIT = 128
NAME_LIMIT = 31
PACK_HEADER = "a4V6"
PACK_NAME = 32

def fail_at(name, message)
  abort "#{MATERIAL_FILE}: #{name}: #{message}"
end

def share?(text)
  text == NONE || (text.match?(/\A\d*\.?\d+\z/) && text.to_f.between?(0, 1))
end

def check(rows, textures)
  abort "#{MATERIAL_FILE} has more than #{LIMIT} materials" if rows.size > LIMIT
  twice = rows.map { |row| row["name"] }.tally.find { |_, count| count > 1 }
  fail_at twice.first, "the name is there two times" if twice
  rows.each do |row|
    name = row["name"]
    fail_at name, "use small letters, digits and _, and at most #{NAME_LIMIT} of them" unless name.match?(/\A[a-z][a-z0-9_]{0,#{NAME_LIMIT - 1}}\z/)
    fail_at name, "the color must look like #8a9c8c" unless row["color"].match?(/\A#\h{6}\z/)
    fail_at name, "#{row["texture"]} is not in #{TEXTURE_FILE}" unless row["texture"] == NONE || textures.include?(row["texture"])
    fail_at name, "the scale must be a number above 0" unless row["scale"] == NONE || (row["scale"].match?(/\A\d*\.?\d+\z/) && row["scale"].to_f.positive?)
    fail_at name, "the kind must be one of #{KINDS.join(", ")}" unless KINDS.include?(row["kind"])
    %w[shine glow].each { |part| fail_at name, "#{part} must be from 0 to 1" unless share?(row[part]) }
    fail_at name, "smooth must be yes or #{NONE}" unless ["yes", NONE].include?(row["smooth"])
  end
end

def read_materials
  head, *lines = File.readlines(MATERIAL_FILE, chomp: true).reject { |line| line.strip.empty? }.map(&:split)
  abort "#{MATERIAL_FILE} must start with: #{COLUMNS.join(" ")}" unless head == COLUMNS
  lines.map do |line|
    fail_at line.first, "the line needs #{COLUMNS.size} values" unless line.size == COLUMNS.size
    COLUMNS.zip(line).to_h
  end
end

def read_textures
  File.read(TEXTURE_FILE).split
end

def write_materials(rows)
  lines = [COLUMNS, *rows.map(&:values)]
  widths = lines.transpose.map { |column| column.map(&:size).max }
  File.write(MATERIAL_FILE, lines.map { |line| "#{line.zip(widths).map { |text, width| text.ljust(width) }.join("  ").rstrip}\n" }.join)
end

def step(text)
  text == NONE ? 0 : (text.to_f * 255).round(half: :even)
end

def table(rows, textures)
  lines = rows.map do |row|
    color = row["color"].delete("#").scan(/../).map(&:hex).join(", ")
    layer = textures.index(row["texture"]) || NO_LAYER
    "  shared.Material { name: \"#{row["name"]}\", color: [#{color}], shine: #{step(row["shine"])}, layer: #{layer}, kind: .#{row["kind"].capitalize}, glow: #{step(row["glow"])} },"
  end
  <<~BLOOD
    namespace materials

    pub const TEXTURES: u64 = #{textures.size}

    pub const MATERIALS: [shared.Material; #{rows.size}] = [
    #{lines.join("
")}
    ]
  BLOOD
end

BLOOD_PACKAGE = <<~BLOOD
  Package {
    name: "materials"
    deps: [Dep { name: "shared" }]
  }
BLOOD

def generate(rows, textures)
  { "package.blood" => BLOOD_PACKAGE, "materials.blood" => table(rows, textures) }.each do |name, text|
    path = "#{OUTPUT_DIR}/#{name}"
    next if File.exist?(path) && File.read(path) == text

    FileUtils.mkdir_p(OUTPUT_DIR)
    File.write(path, text)
  end
end

def changed(row, textures)
  options = COLUMNS.drop(1).to_h { |column| [column, ENV.fetch(column.upcase, nil)] }.compact
  made = row.merge(options)
  made["color"] = "##{made["color"].delete("#").downcase}"
  check([made], textures)
  made
end

def named(rows, name)
  rows.find { |row| row["name"] == name } || abort("#{MATERIAL_FILE} has no material #{name}")
end

def packed_names
  File.open(MODEL_FILE, "rb") do |file|
    magic, count = file.read(28).unpack(PACK_HEADER)
    abort "#{MODEL_FILE} is damaged or old" unless magic == "PIX4"
    Array.new(count) { file.read(PACK_NAME).delete("\0") }
  end
end

rows = read_materials
textures = read_textures
check(rows, textures)
name = ENV.fetch("NAME", nil)
case ARGV.first
when nil
  generate(rows, textures)
when "add"
  abort "Give the new material a name: NAME=moss, and a material to start from: LIKE=stone" unless name && ENV["LIKE"]
  abort "#{MATERIAL_FILE} already has #{name}" if rows.any? { |row| row["name"] == name }
  source = named(rows, ENV.fetch("LIKE"))
  rows.insert(rows.index(source) + 1, changed(source.merge("name" => name), textures))
  check(rows, textures)
  write_materials(rows)
  puts "Added #{name}. Use it in tools/blender/camp, then run `rake assets:models`"
when "change"
  row = named(rows, name)
  made = changed(row, textures)
  export = %w[scale smooth].any? { |column| made[column] != row[column] }
  rows[rows.index(row)] = made
  write_materials(rows)
  puts made.map { |key, value| "#{key} #{value}" }.join("  ")
  puts "The scale and smooth need `rake assets:models`" if export
when "list"
  packed = packed_names
  puts File.read(MATERIAL_FILE)
  missing = rows.map { |row| row["name"] } - packed
  puts "", "Not in the models yet: #{missing.join(", ")}" if missing.any?
else
  abort "Unknown command #{ARGV.first}"
end

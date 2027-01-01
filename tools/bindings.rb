# frozen_string_literal: true

require "json"
require "open3"
require "tempfile"

BLOOD_NUMBERS = {
  "bool" => "bool", "_Bool" => "bool", "float" => "f32", "double" => "f64",
  "char" => "i8", "signed char" => "i8", "unsigned char" => "u8",
  "short" => "i16", "unsigned short" => "u16", "int" => "i32", "unsigned int" => "u32",
  "long long" => "i64", "unsigned long long" => "u64",
  "int8_t" => "i8", "uint8_t" => "u8", "int16_t" => "i16", "uint16_t" => "u16",
  "int32_t" => "i32", "uint32_t" => "u32", "int64_t" => "i64", "uint64_t" => "u64",
  "size_t" => "std.ffi.CSize", "uintptr_t" => "std.ffi.CSize"
}.freeze
BLOOD_WORDS = %w[type from move mut let fn in if else match loop for while return priv pub view layer service test fail fails needs provide defer where impl trait enum struct const async use as try catch break continue is keep].freeze

Bindings = Struct.new(:header, :includes, :prefix, :short, :service, :functions, :structs, :constants, :nullable, :shareable, :extra, keyword_init: true)

class BindingsWriter
  def initialize(bindings)
    @bindings = bindings
    @short = bindings.short
    nodes = syntax_tree
    @functions = by_name(nodes, "FunctionDecl")
    @typedefs = by_name(nodes, "TypedefDecl")
    records = nodes.select { |node| node["kind"] == "RecordDecl" }
    @records = records.select { |node| node["completeDefinition"] }.to_h { |node| [node["name"], node] }
    @enums = nodes.select { |node| node["kind"] == "EnumDecl" }
    @values = nodes.select { |node| node["kind"] == "VarDecl" && node["storageClass"] == "static" }
    @enum_names = @enums.map { |node| node["name"] }
    @needed = []
    @handles = []
  end

  def write
    operations = @bindings.functions.map { |name| operation(name) }
    (@bindings.structs || []).each { |name| need(name) }
    structs = []
    index = 0
    while index < @needed.length
      structs << struct(@needed[index])
      index += 1
    end
    text = +""
    @handles.sort.each { |name| text << "@repr(transparent)\n@derive(Copy, Eq)\npub struct #{type_name(name)} { priv raw: u64 }\n\n" }
    text << structs.sort.join("\n")
    text << "\n" unless structs.empty?
    text << constants
    text << "pub #{"shareable " if @bindings.shareable}extern service #{@bindings.service} {\n#{operations.join}#{extra}}\n"
    text
  end

  private

  def extra
    (@bindings.extra || []).map { |line| "  #{line}\n" }.join
  end

  def syntax_tree
    Tempfile.create(["bindings", ".c"]) do |file|
      file.write(Array(@bindings.header).map { |header| "#include \"#{header}\"\n" }.join)
      file.flush
      output, status = Open3.capture2("clang", "-w", "-fsyntax-only", "-Xclang", "-ast-dump=json", *@bindings.includes.map { |path| "-I#{path}" }, file.path)
      abort "clang does not read #{@bindings.header}" unless status.success?
      JSON.parse(output, max_nesting: false)["inner"]
    end
  end

  def by_name(nodes, kind)
    nodes.select { |node| node["kind"] == kind }.to_h { |node| [node["name"], node] }
  end

  def type_name(name)
    @short + short_name(name).delete("_").sub(/^[a-z]/, &:upcase)
  end

  def short_name(name)
    name.sub(/\A#{@bindings.prefix}/i, "").delete_prefix("_")
  end

  def snake(name)
    name.gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').gsub(/([a-z\d])([A-Z])/, '\1_\2').gsub(/__+/, "_").downcase
  end

  def word(name)
    text = snake(name)
    BLOOD_WORDS.include?(text) ? "#{text}_" : text
  end

  def need(name)
    @needed << name unless @needed.include?(name)
    type_name(name)
  end

  def bare(text)
    text.gsub(/\b(const|struct|enum|volatile|restrict)\b/, "").strip.squeeze(" ")
  end

  def resolve(text)
    name = bare(text)
    20.times do
      return [:number, BLOOD_NUMBERS[name]] if BLOOD_NUMBERS.key?(name)
      return [:enum, name] if @enum_names.include?(name)
      return [:record, name] if @records.key?(name)
      return [:function, name] if name.include?("(")
      return [:pointer, name] if name.end_with?("*")

      typedef = @typedefs[name] || (return [:unknown, name])
      target = typedef["type"]["qualType"]
      if target.end_with?("*") && !@records.key?(bare(target.delete_suffix("*"))) && bare(target.delete_suffix("*")) != "void" && !target.include?("(")
        return [:handle, name]
      end
      inner = bare(target)
      return [:unknown, name] if inner == name && !@records.key?(inner)
      return [:record, @records.key?(name) ? name : inner] if @records.key?(inner)

      name = inner
    end
    [:unknown, name]
  end

  def handle(name)
    @handles << name unless @handles.include?(name)
    type_name(name)
  end

  def field_type(text)
    value_type(text).sub(/Option<(.*?)>(;|\]|\z)/) { "#{$1}#{$2}" }
  end

  def value_type(text)
    if (array = text.match(/\A(.*?)\s*\[(\d+)\]\z/))
      return "[#{value_type(array[1])}; #{array[2]}]"
    end
    kind, name = resolve(text)
    case kind
    when :number then name
    when :enum then "u32"
    when :record then need(name)
    when :handle then "Option<#{handle(name)}>"
    when :pointer, :function then "Option<std.ffi.Ptr<u8>>"
    else abort "#{@bindings.service} has no type for #{text}"
    end
  end

  def zero(type)
    case type
    when "bool" then "false"
    when "f32", "f64" then "0.0"
    when "std.ffi.CSize" then "std.ffi.CSize.from_u64(0)"
    when /\Astd\.ffi\.Ptr/ then "std.ffi.Ptr.null()"
    when *@handles.map { |handle| type_name(handle) } then "#{type} { raw: 0 }"
    when /\A\[(.*); (\d+)\]\z/ then "[#{zero($1)}; #{$2}]"
    when /\A[iu]\d+\z/ then "0"
    else "#{type} {}"
    end
  end

  def struct(name)
    fields = @records.fetch(name)["inner"].select { |node| node["kind"] == "FieldDecl" }
    lines = fields.map do |field|
      type = field_type(field["type"]["qualType"])
      "  pub #{word(field["name"])}: #{type} = #{zero(type)}\n"
    end
    "@repr(C)\n@derive(Copy)\npub struct #{type_name(name)} {\n#{lines.join}}\n"
  end

  def parameter(node, function)
    name = word(node["name"])
    text = node["type"]["qualType"]
    nullable = @bindings.nullable&.include?("#{function}.#{node["name"]}")
    kind, target = resolve(text)
    case kind
    when :handle
      type = handle(target)
      return "#{name}: #{nullable ? "Option<#{type}>" : type}"
    when :record then return "move #{name}: #{need(target)}"
    when :number, :enum then return "#{name}: #{kind == :enum ? "u32" : target}"
    when :function then return "#{name}: Option<std.ffi.Ptr<u8>>"
    end
    inner = text.sub(/\*\s*(const)?\s*\z/, "")
    constant = inner.include?("const")
    return "#{name}: #{nullable ? "Option<std.ffi.CStr>" : "std.ffi.CStr"}" if bare(inner) == "char" && constant

    kind, target = resolve(inner)
    if kind == :record && !nullable
      return "#{constant ? "" : "mut "}#{name}: #{need(target)}"
    end
    return "mut #{name}: #{target}" if kind == :number && !constant && !nullable && target != "u8"

    opaque = @typedefs[bare(inner)] && kind == :unknown
    return "#{name}: #{nullable ? "Option<#{handle(bare(inner))}>" : handle(bare(inner))}" if opaque && bare(inner) != "void"

    "#{name}: Option<std.ffi.#{constant ? "Ptr" : "MutPtr"}<u8>>"
  end

  def result(text)
    return "" if text == "void"

    kind, target = resolve(text)
    return " -> Option<std.ffi.CStr>" if text.match?(/\Aconst char \*\z/)

    if kind == :pointer
      inner = bare(text.sub(/\*\s*\z/, ""))
      return " -> Option<#{handle(inner)}>" if @typedefs[inner] && resolve(inner).first == :unknown
      return " -> Option<std.ffi.Ptr<u8>>"
    end
    " -> #{kind == :record ? need(target) : value_type(text)}"
  end

  def operation(name)
    node = @functions.fetch(name) { abort "#{@bindings.header} has no #{name}" }
    parameters = (node["inner"] || []).select { |inner| inner["kind"] == "ParmVarDecl" }
    list = parameters.map { |inner| parameter(inner, name) }.join(", ")
    "  fn #{word(short_name(name))}(#{list})#{result(node["type"]["qualType"][/\A(.*?)\s*\(/, 1])} = \"#{name}\"\n"
  end

  def constants
    wanted = @bindings.constants || []
    found = @enums.flat_map do |enum|
      value = -1
      (enum["inner"] || []).select { |node| node["kind"] == "EnumConstantDecl" }.filter_map do |node|
        given = constant_value(node)
        value = given || (value + 1)
        next unless wanted.any? { |pattern| File.fnmatch?(pattern, node["name"]) } && !node["name"].end_with?("Force32")

        "pub const #{snake(short_name(node["name"])).upcase}: u32 = #{value & 0xffffffff}\n"
      end
    end
    found += @values.select { |node| wanted.any? { |pattern| File.fnmatch?(pattern, node["name"]) } }.map do |node|
      "pub const #{snake(short_name(node["name"])).upcase}: u64 = #{constant_value(node) & 0xffffffffffffffff}\n"
    end
    found.empty? ? "" : "#{found.join}\n"
  end

  def constant_value(node)
    return node["value"].to_i if node["value"]
    abort "#{@bindings.service} has a constant that is not one number" if node["kind"] == "BinaryOperator"

    (node["inner"] || []).each do |inner|
      found = constant_value(inner)
      return found if found
    end
    nil
  end
end

def bindings_write(path, namespace, bindings)
  File.write(path, "namespace #{namespace}\n\n#{BindingsWriter.new(bindings).write}")
end

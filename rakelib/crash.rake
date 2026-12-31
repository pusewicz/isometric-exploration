# frozen_string_literal: true

CRASH_KINDS = { "Assertion" => /blood trap: assertion_failed in diagnostics/, "Bounds" => /blood trap: bounds_check .*index 5 out of bounds for len 3/,
                "Memory" => /blood crash: .*(SIG(SEGV|BUS)|exception 0xc0000005)/, "Stack" => /blood (crash|trap): .*(SIG(SEGV|BUS)|stack|exception 0xc00000fd)/ }.freeze
CRASH_TRAP_EXIT_CODE = 101
CRASH_DATA_DIR = "#{BUILD_DIR}/crash_data".freeze

def check_crash_reports(binary, kinds = CRASH_KINDS)
  kinds.each do |kind, message|
    rm_rf CRASH_DATA_DIR, verbose: false
    _, status = yield(binary, "--crash", kind, "--data", CRASH_DATA_DIR, "--mute", "--frames", "1")
    abort "#{kind}: the game did not crash, but ended with #{status}" unless status.signaled? || status.exitstatus.to_i >= CRASH_TRAP_EXIT_CODE

    path = "#{CRASH_DATA_DIR}/crash.txt"
    abort "#{kind}: the game wrote no report" unless File.exist?(path)

    report = File.read(path, encoding: "UTF-8")
    abort "#{kind}: the report has no message:\n#{report}" unless report.match?(message)
    abort "#{kind}: the report has no commit, GPU, system or display" unless %w[Commit GPU System Display].all? { |fact| report.include?("#{fact}: ") }
    abort "#{kind}: the report has no call stack:\n#{report}" unless report.scan(/\+0x\h+/).size >= 2
    abort "#{kind}: the report has a private path:\n#{report}" if report.include?(Dir.home) || report.include?(Dir.pwd)
    yield(binary, "--data", CRASH_DATA_DIR, "--mute", "--frames", "1")
    log = FileList["#{CRASH_DATA_DIR}/log*.txt"].map { |file| File.read(file, encoding: "UTF-8") }.join
    abort "#{kind}: the next start does not tell about the report" unless log.include?("The last run crashed")
  end
  puts "The reports of #{kinds.size} crashes are correct"
end

def crash_binary(system)
  case system
  when "macOS" then { path: symbols_binary("#{BUILD_DIR}/macos-aarch64/release/#{GAME.fetch(:id)}"), base: 0x100000000 }
  when "Linux" then { path: symbols_binary("#{BUILD_DIR}/linux-x86_64/release/#{GAME.fetch(:id)}"), base: 0 }
  else abort "The report does not name a system that keeps symbols"
  end
end

def procedure_table(path)
  abort "#{path} is missing. Build the release that made the report" unless File.exist?(path)

  output, status = Open3.capture2("nm", path)
  abort "nm cannot read #{path}" unless status.success?
  output.scan(/^(\h+) [Tt] (.*)$/).map { |address, name| [address.hex, name.delete_prefix("_")] }.sort_by(&:first)
end

desc "Show a crash report (REPORT) of a release binary, with the procedures from the binary in #{BUILD_DIR}"
task :crash do
  report = File.read(ENV.fetch("REPORT") { abort "Set REPORT to a crash.txt" }, encoding: "UTF-8")
  binary = crash_binary(report[/^System: (\w+)/, 1])
  table = procedure_table(binary.fetch(:path))
  puts(report.gsub(/^(#{Regexp.escape(GAME.fetch(:id))}\+0x(\h+)).*$/) do
    address = binary.fetch(:base) + $2.hex
    following = table.bsearch_index { |start, _| start > address } || table.size
    "#{$1} #{table[following - 1].last}"
  end)
end

namespace :smoke do
  desc "Crash in #{CRASH_KINDS.size} ways and check the reports; needs an unlocked display"
  task crash: "build:debug" do
    check_crash_reports(host_binary(:debug)) { |*command| Open3.capture2e(*command) }
  end
end

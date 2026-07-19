# encoding: UTF-8

require "tmpdir"

project_root = File.expand_path("..", __dir__)
fixture = File.join(__dir__, "fixtures", "surge.conf")
helper = File.join(project_root, "lib", "prepare_profile.rb")

Dir.mktmpdir("surge-vless-prepare.") do |directory|
  profile = File.join(directory, "prepared.conf")
  mapping = File.join(directory, "nodes.tsv")
  environment = {
    "SURGE_VLESS_BRIDGE_TEST_OCCUPIED_PORTS" => "17891,17895",
    "SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE" => "1"
  }

  system(
    environment,
    "/usr/bin/ruby",
    helper,
    fixture,
    profile,
    mapping,
    "/usr/local/bin/surge-vless-bridge",
    "17891",
    "17999"
  ) || abort("profile preparation failed")

  prepared = File.read(profile, encoding: "UTF-8")
  abort "managed header was preserved" if prepared.include?("#!MANAGED-CONFIG")
  abort "prepared marker is missing" unless prepared.start_with?("# Prepared locally")

  rows = File.readlines(mapping, chomp: true, encoding: "UTF-8").reject { |line| line.start_with?("#") }
  abort "expected nine mappings" unless rows.length == 9

  parsed = rows.map { |line| line.split("\t", -1) }
  ids = parsed.map { |row| row[0] }
  sources = parsed.map { |row| row[1] }
  ports = parsed.map { |row| Integer(row[3], 10) }
  abort "duplicate IDs" unless ids.uniq.length == ids.length
  abort "duplicate ports" unless ports.uniq.length == ports.length
  abort "occupied port was retained" if ports.include?(17_891) || ports.include?(17_895)
  abort "source name was not parsed" unless sources.first == "🇯🇵 DMIT"

  parsed.each do |row|
    policy_name = Regexp.escape(row[2])
    port = row[3]
    abort "prepared profile and mapping disagree" unless prepared.match?(/^#{policy_name} = .*local-port = #{port}(?:,|$)/)
  end

  reduced_source = File.join(directory, "reduced.conf")
  reduced_profile = File.join(directory, "reduced-prepared.conf")
  reduced_mapping = File.join(directory, "reduced-nodes.tsv")
  reduced_lines = File.readlines(fixture, encoding: "UTF-8").reject do |line|
    line.start_with?("🇭🇰 RFC HKCO VLESS = external")
  end
  File.write(reduced_source, reduced_lines.join, mode: "w:UTF-8")
  system(
    { "SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE" => "1" },
    "/usr/bin/ruby",
    helper,
    reduced_source,
    reduced_profile,
    reduced_mapping,
    "/usr/local/bin/surge-vless-bridge",
    "17891",
    "17999",
    out: File::NULL
  ) || abort("reduced profile preparation failed")
  reduced_rows = File.readlines(reduced_mapping, encoding: "UTF-8").reject { |line| line.start_with?("#") }
  abort "dynamic node removal was not reflected" unless reduced_rows.length == 8
end

puts "profile preparation test passed"

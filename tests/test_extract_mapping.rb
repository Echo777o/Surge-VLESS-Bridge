# encoding: UTF-8

require "tmpdir"

project_root = File.expand_path("..", __dir__)
fixture = File.join(__dir__, "fixtures", "surge.conf")
helper = File.join(project_root, "lib", "extract_mapping.rb")

Dir.mktmpdir("surge-vless-mapping.") do |directory|
  mapping = File.join(directory, "nodes.tsv")
  system(
    "/usr/bin/ruby",
    helper,
    fixture,
    mapping,
    "/usr/local/bin/surge-vless-bridge"
  ) || abort("mapping extraction failed")

  rows = File.readlines(mapping, chomp: true, encoding: "UTF-8").reject { |line| line.start_with?("#") }
  abort "expected nine mappings" unless rows.length == 9

  parsed = rows.map { |line| line.split("\t", -1) }
  ids = parsed.map { |row| row[0] }
  sources = parsed.map { |row| row[1] }
  ports = parsed.map { |row| Integer(row[3], 10) }
  abort "duplicate IDs" unless ids.uniq.length == ids.length
  abort "ports do not match the managed profile" unless ports == (17_891..17_899).to_a
  abort "source name was not parsed" unless sources.first == "🇯🇵 DMIT"

  reduced_source = File.join(directory, "reduced.conf")
  reduced_mapping = File.join(directory, "reduced-nodes.tsv")
  reduced_lines = File.readlines(fixture, encoding: "UTF-8").reject do |line|
    line.start_with?("🇭🇰 RFC HKCO VLESS = external")
  end
  File.write(reduced_source, reduced_lines.join, mode: "w:UTF-8")
  system(
    "/usr/bin/ruby",
    helper,
    reduced_source,
    reduced_mapping,
    "/usr/local/bin/surge-vless-bridge",
    out: File::NULL
  ) || abort("reduced mapping extraction failed")
  reduced_rows = File.readlines(reduced_mapping, encoding: "UTF-8").reject { |line| line.start_with?("#") }
  abort "dynamic node removal was not reflected" unless reduced_rows.length == 8

  duplicate_source = File.join(directory, "duplicate.conf")
  duplicate_text = File.read(fixture, encoding: "UTF-8").sub("local-port = 17892", "local-port = 17891")
  File.write(duplicate_source, duplicate_text, mode: "w:UTF-8")
  duplicate_ok = system(
    "/usr/bin/ruby",
    helper,
    duplicate_source,
    File.join(directory, "duplicate.tsv"),
    "/usr/local/bin/surge-vless-bridge",
    out: File::NULL,
    err: File::NULL
  )
  abort "duplicate managed local-port was accepted" if duplicate_ok
end

puts "mapping extraction test passed"

# encoding: UTF-8

require "socket"

Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source_path, profile_output_path, mapping_output_path, launcher_path, port_min_arg, port_max_arg = ARGV
abort "usage: prepare_profile.rb SOURCE_PROFILE OUTPUT_PROFILE OUTPUT_MAPPING LAUNCHER PORT_MIN PORT_MAX" unless port_max_arg

port_min = Integer(port_min_arg, 10)
port_max = Integer(port_max_arg, 10)
abort "invalid allocation range" unless port_min.between?(1024, 65_535) && port_max.between?(port_min, 65_535)

max_profile_bytes = 4 * 1024 * 1024
abort "Surge profile is larger than #{max_profile_bytes} bytes" if File.size(source_path) > max_profile_bytes

def split_fields(text)
  fields = []
  current = +""
  quoted = false
  escaped = false

  text.each_char do |character|
    if escaped
      current << character
      escaped = false
    elsif quoted && character == "\\"
      current << character
      escaped = true
    elsif character == '"'
      current << character
      quoted = !quoted
    elsif character == "," && !quoted
      fields << current.strip
      current = +""
    else
      current << character
    end
  end

  abort "unterminated quote in Bridge external policy" if quoted
  fields << current.strip
  fields
end

def assignment(field)
  match = field.match(/\A([A-Za-z0-9-]+)\s*=\s*(.*)\z/)
  match ? [match[1].downcase, match[2]] : nil
end

def unquote(value)
  value = value.strip
  return value unless value.start_with?('"')
  abort "invalid quoted value" unless value.end_with?('"') && value.length >= 2

  value[1...-1].gsub(/\\([\\"])/) { Regexp.last_match(1) }
end

def safe_text!(label, value)
  abort "#{label} is empty" if value.empty?
  abort "#{label} contains a control character" if value.match?(/[\u0000-\u001f\u007f]/)
  abort "#{label} contains a tab" if value.include?("\t")
end

test_occupied = ENV.fetch("SURGE_VLESS_BRIDGE_TEST_OCCUPIED_PORTS", "")
  .split(",")
  .reject(&:empty?)
  .map { |value| Integer(value, 10) }
test_assume_free = ENV.fetch("SURGE_VLESS_BRIDGE_TEST_ASSUME_FREE", "0") == "1"

def port_available?(port, test_occupied, test_assume_free)
  return false if test_occupied.include?(port)
  return true if test_assume_free

  tcp = nil
  udp = nil
  begin
    tcp = TCPServer.new("127.0.0.1", port)
    udp = UDPSocket.new
    udp.bind("127.0.0.1", port)
    true
  rescue SystemCallError
    false
  ensure
    udp.close if udp
    tcp.close if tcp
  end
end

lines = File.readlines(source_path, chomp: true, encoding: "UTF-8")
section = nil
entries = []

lines.each_with_index do |line, index|
  stripped = line.strip
  if (match = stripped.match(/\A\[([^\]]+)\]\z/))
    section = match[1]
    next
  end
  next unless section == "Proxy"
  next if stripped.empty? || stripped.start_with?("#", ";", "//")
  next unless line.include?("=")

  policy_name, rhs = line.split("=", 2).map(&:strip)
  fields = split_fields(rhs)
  next unless fields.first.to_s.casecmp("external").zero?

  parsed = fields.each_with_index.each_with_object([]) do |(field, field_index), values|
    pair = assignment(field)
    values << [pair[0], pair[1], field_index] if pair
  end
  exec_value = parsed.find { |key, _value, _index| key == "exec" }
  next unless exec_value && unquote(exec_value[1]) == launcher_path

  args = parsed.select { |key, _value, _index| key == "args" }.map { |_key, value, _index| unquote(value) }
  abort "Bridge policy #{policy_name.inspect} must provide ID and source name as two args" if args.length < 2

  node_id = args[0]
  source_name = args[1]
  safe_text!("Bridge policy name", policy_name)
  safe_text!("Bridge ID", node_id)
  safe_text!("VLESS source name", source_name)
  abort "invalid Bridge ID: #{node_id}" unless node_id.match?(/\A[A-Za-z0-9][A-Za-z0-9._-]{0,63}\z/)

  port_fields = parsed.select { |key, _value, _index| key == "local-port" }
  abort "Bridge policy #{policy_name.inspect} must have exactly one local-port" unless port_fields.length == 1
  preferred_port = Integer(unquote(port_fields[0][1]), 10)
  abort "invalid local-port for #{policy_name.inspect}" unless preferred_port.between?(1024, 65_535)

  address_field = parsed.find { |key, _value, _index| key == "addresses" }
  address = address_field ? unquote(address_field[1]) : ""
  safe_text!("Bridge address", address) unless address.empty?

  entries << {
    line_index: index,
    fields: fields,
    port_field_index: port_fields[0][2],
    policy_name: policy_name,
    node_id: node_id,
    source_name: source_name,
    preferred_port: preferred_port,
    address: address
  }
end

abort "Surge profile has no Bridge external policies" if entries.empty?
abort "Surge profile has too many Bridge external policies" if entries.length > 128

{
  "Bridge ID" => entries.map { |entry| entry[:node_id] },
  "Surge policy name" => entries.map { |entry| entry[:policy_name] },
  "VLESS source name" => entries.map { |entry| entry[:source_name] }
}.each do |label, values|
  abort "duplicate #{label}" unless values.uniq.length == values.length
end

allocated = {}
entries.each do |entry|
  preferred = entry[:preferred_port]
  if !allocated.key?(preferred) && port_available?(preferred, test_occupied, test_assume_free)
    allocated[preferred] = true
    entry[:selected_port] = preferred
  end
end

entries.each do |entry|
  next if entry[:selected_port]
  selected = (port_min..port_max).find do |candidate|
    !allocated.key?(candidate) && port_available?(candidate, test_occupied, test_assume_free)
  end
  abort "no free TCP/UDP port is available in #{port_min}-#{port_max}" unless selected
  allocated[selected] = true
  entry[:selected_port] = selected
end

entries.each do |entry|
  selected = entry[:selected_port]
  entry[:fields][entry[:port_field_index]] = "local-port = #{selected}"
  lines[entry[:line_index]] = "#{entry[:policy_name]} = #{entry[:fields].join(', ')}"
end

lines.reject! { |line| line.lstrip.start_with?("#!MANAGED-CONFIG") }
lines.unshift("# Prepared locally by surge-vless-bridge; run prepare to refresh the remote profile.")

File.write(profile_output_path, lines.join("\n") + "\n", mode: "w:UTF-8")

mapping_lines = ["# id\tsource_name\tsurge_name\tlocal_port\taddress"]
entries.each do |entry|
  mapping_lines << [
    entry[:node_id],
    entry[:source_name],
    entry[:policy_name],
    entry[:selected_port],
    entry[:address]
  ].join("\t")
end
File.write(mapping_output_path, mapping_lines.join("\n") + "\n", mode: "w:UTF-8")

entries.each do |entry|
  next if entry[:selected_port] == entry[:preferred_port]
  puts "port-adjusted: #{entry[:policy_name]} #{entry[:preferred_port]} -> #{entry[:selected_port]}"
end
puts "prepared-nodes: #{entries.length}"

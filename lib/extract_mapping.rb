# encoding: UTF-8

Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source_path, mapping_output_path, launcher_path = ARGV
abort "usage: extract_mapping.rb SURGE_PROFILE OUTPUT_MAPPING LAUNCHER" unless launcher_path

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

section = nil
entries = []

File.readlines(source_path, chomp: true, encoding: "UTF-8").each do |line|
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

  parsed = fields.each_with_object([]) do |field, values|
    pair = assignment(field)
    values << pair if pair
  end
  exec_value = parsed.find { |key, _value| key == "exec" }
  next unless exec_value && unquote(exec_value[1]) == launcher_path

  args = parsed.select { |key, _value| key == "args" }.map { |_key, value| unquote(value) }
  abort "Bridge policy #{policy_name.inspect} must provide ID and source name as two args" if args.length < 2

  node_id = args[0]
  source_name = args[1]
  safe_text!("Bridge policy name", policy_name)
  safe_text!("Bridge ID", node_id)
  safe_text!("Bridge source name", source_name)
  abort "invalid Bridge ID: #{node_id}" unless node_id.match?(/\A[A-Za-z0-9][A-Za-z0-9._-]{0,63}\z/)

  port_fields = parsed.select { |key, _value| key == "local-port" }
  abort "Bridge policy #{policy_name.inspect} must have exactly one local-port" unless port_fields.length == 1
  local_port = Integer(unquote(port_fields[0][1]), 10)
  abort "invalid local-port for #{policy_name.inspect}" unless local_port.between?(1024, 65_535)

  address_field = parsed.find { |key, _value| key == "addresses" }
  address = address_field ? unquote(address_field[1]) : ""
  safe_text!("Bridge address", address) unless address.empty?

  entries << {
    policy_name: policy_name,
    node_id: node_id,
    source_name: source_name,
    local_port: local_port,
    address: address
  }
end

abort "Surge profile has no Bridge external policies" if entries.empty?
abort "Surge profile has too many Bridge external policies" if entries.length > 128

{
  "Bridge ID" => entries.map { |entry| entry[:node_id] },
  "Surge policy name" => entries.map { |entry| entry[:policy_name] },
  "Bridge source name" => entries.map { |entry| entry[:source_name] },
  "local-port" => entries.map { |entry| entry[:local_port] }
}.each do |label, values|
  abort "duplicate #{label}" unless values.uniq.length == values.length
end

mapping_lines = ["# id\tsource_name\tsurge_name\tlocal_port\taddress"]
entries.each do |entry|
  mapping_lines << [
    entry[:node_id],
    entry[:source_name],
    entry[:policy_name],
    entry[:local_port],
    entry[:address]
  ].join("\t")
end
File.write(mapping_output_path, mapping_lines.join("\n") + "\n", mode: "w:UTF-8")

puts "mapped-nodes: #{entries.length}"
